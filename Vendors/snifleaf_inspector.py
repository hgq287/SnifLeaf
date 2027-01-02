import asyncio
import base64
import json
import os
import sys
from urllib.parse import parse_qs, unquote, urlparse
from mitmproxy import http

MAX_TRACKED_CONNECTIONS = 4096
ATTRIBUTION_PREFIX = "snifleaf:"


def _parse_attribution_header(header_value):
    if not header_value or not header_value.lower().startswith("basic "):
        return None
    token = header_value[6:].strip()
    try:
        decoded = base64.b64decode(token).decode("utf-8")
    except Exception:
        return None
    if not decoded.startswith(ATTRIBUTION_PREFIX):
        return None
    raw_label = decoded[len(ATTRIBUTION_PREFIX):]
    label = unquote(raw_label).strip()
    return label or None


def _normalize_process_name(raw_name):
    if not raw_name:
        return None
    text = str(raw_name).strip()
    if not text:
        return None
    if "/" in text:
        text = os.path.basename(text)
    return text or None


class SnifLeafInspector:
    def __init__(self):
        self._peer_process_map = {}
        self._client_app_map = {}
        self._intercept_watch_task = None
        self._last_intercept_mtime = None
        self._last_intercept_spec = None
        self._hook_local_redirector()

    def _hook_local_redirector(self):
        try:
            from mitmproxy.proxy import mode_servers

            redirector_cls = getattr(mode_servers, "LocalRedirectorInstance", None)
            if redirector_cls is None:
                return
            if getattr(redirector_cls, "_snifleaf_hooked", False):
                return

            original_handler = redirector_cls.redirector_handle_stream
            inspector = self

            async def wrapped_handle_stream(cls, stream):
                try:
                    peername = stream.get_extra_info("peername")
                    proc_name = _normalize_process_name(stream.get_extra_info("process_name"))
                    pid = stream.get_extra_info("pid")
                    if peername is not None and (proc_name or pid is not None):
                        inspector._remember_peer_process(peername, proc_name, pid)
                except Exception:
                    pass
                return await original_handler(stream)

            redirector_cls.redirector_handle_stream = classmethod(wrapped_handle_stream)
            redirector_cls._snifleaf_hooked = True
        except Exception as exc:
            print(f"SnifLeafInspector: could not attach local process hook: {exc}", file=sys.stderr, flush=True)

    def _remember_peer_process(self, peername, proc_name, pid):
        if len(self._peer_process_map) >= MAX_TRACKED_CONNECTIONS:
            oldest_key = next(iter(self._peer_process_map))
            self._peer_process_map.pop(oldest_key, None)
        self._peer_process_map[peername] = (proc_name, int(pid) if pid is not None else None)

    def _remember_client_app(self, client_id, app_label):
        if not client_id or not app_label:
            return
        if len(self._client_app_map) >= MAX_TRACKED_CONNECTIONS:
            oldest_key = next(iter(self._client_app_map))
            self._client_app_map.pop(oldest_key, None)
        self._client_app_map[client_id] = app_label

    def running(self):
        intercept_file = os.environ.get("SNIFLEAF_INTERCEPT_FILE")
        if intercept_file and self._intercept_watch_task is None:
            try:
                loop = asyncio.get_running_loop()
                self._intercept_watch_task = loop.create_task(self._watch_intercept_file(intercept_file))
            except RuntimeError:
                pass

    def done(self):
        if self._intercept_watch_task is not None:
            self._intercept_watch_task.cancel()
            self._intercept_watch_task = None

    async def _watch_intercept_file(self, path):
        while True:
            try:
                await asyncio.sleep(0.4)
                if not os.path.exists(path):
                    continue
                stat = os.stat(path)
                if self._last_intercept_mtime == stat.st_mtime_ns:
                    continue
                self._last_intercept_mtime = stat.st_mtime_ns
                with open(path, "r", encoding="utf-8") as handle:
                    spec = handle.read().strip()
                if spec == self._last_intercept_spec:
                    continue
                self._last_intercept_spec = spec
                self._apply_live_intercept(spec)
            except asyncio.CancelledError:
                break
            except Exception as exc:
                print(f"SnifLeafInspector: intercept watch error: {exc}", file=sys.stderr, flush=True)

    def _apply_live_intercept(self, spec):
        try:
            from mitmproxy.proxy import mode_servers

            redirector_cls = getattr(mode_servers, "LocalRedirectorInstance", None)
            server = getattr(redirector_cls, "_server", None) if redirector_cls is not None else None
            if server is None:
                return
            own_pid = os.getpid()
            effective_spec = f"{spec},!{own_pid}" if spec else f"!{own_pid}"
            server.set_intercept(effective_spec)
        except Exception as exc:
            print(f"SnifLeafInspector: set_intercept failed: {exc}", file=sys.stderr, flush=True)

    def http_connect(self, flow: http.HTTPFlow):
        header_val = flow.request.headers.get("Proxy-Authorization")
        app_label = _parse_attribution_header(header_val)
        if app_label:
            self._remember_client_app(getattr(flow.client_conn, "id", None), app_label)
            flow.request.headers.pop("Proxy-Authorization", None)

    def request(self, flow: http.HTTPFlow):
        header_val = flow.request.headers.get("Proxy-Authorization")
        app_label = _parse_attribution_header(header_val)
        if app_label:
            flow.metadata["snifleaf_source_app"] = app_label
            self._remember_client_app(getattr(flow.client_conn, "id", None), app_label)
            flow.request.headers.pop("Proxy-Authorization", None)
        else:
            client_id = getattr(flow.client_conn, "id", None)
            if client_id in self._client_app_map:
                flow.metadata["snifleaf_source_app"] = self._client_app_map[client_id]

    def client_disconnected(self, client):
        client_id = getattr(client, "id", None)
        if client_id is not None:
            self._client_app_map.pop(client_id, None)
        peername = getattr(client, "peername", None)
        if peername is not None:
            self._peer_process_map.pop(peername, None)

    def _resolve_process_info(self, flow: http.HTTPFlow):
        source_app = flow.metadata.get("snifleaf_source_app")
        if source_app:
            return (source_app, None)

        client_id = getattr(flow.client_conn, "id", None)
        if client_id in self._client_app_map:
            return (self._client_app_map[client_id], None)

        peername = getattr(flow.client_conn, "peername", None)
        if peername in self._peer_process_map:
            return self._peer_process_map[peername]

        meta_name = _normalize_process_name(flow.metadata.get("process_name"))
        meta_pid = flow.metadata.get("pid")
        if meta_name or meta_pid is not None:
            return (meta_name, int(meta_pid) if meta_pid is not None else None)

        return (None, None)

    def response(self, flow: http.HTTPFlow):
        if not flow.response:
            return
        try:
            content_type = flow.response.headers.get("Content-Type", "").lower()
            excluded_types = [
                "image",
                "font",
                "javascript",
                "css",
                "video",
                "audio",
                "zip",
                "octet-stream",
                "application/pdf",
            ]
            if any(x in content_type for x in excluded_types):
                return

            parsed_url = urlparse(flow.request.url)
            host = parsed_url.netloc
            path = parsed_url.path

            query_params_dict = parse_qs(parsed_url.query)
            simplified_query_params = {k: v[0] for k, v in query_params_dict.items()} if query_params_dict else {}
            query_params_json_str = json.dumps(simplified_query_params, ensure_ascii=False) if simplified_query_params else None

            request_body_content = None
            request_content = flow.request.content
            if request_content:
                try:
                    if len(request_content) <= 102400:
                        request_body_content = request_content.decode("utf-8")
                    else:
                        prefix = request_content[:102400].decode("utf-8", errors="replace")
                        request_body_content = f"{prefix}\n[Content Truncated: {len(request_content)} bytes total]"
                except UnicodeDecodeError:
                    request_body_content = base64.b64encode(request_content).decode("utf-8")

            response_body_content = None
            response_content = flow.response.content
            if response_content:
                try:
                    if len(response_content) <= 102400:
                        response_body_content = response_content.decode("utf-8")
                    else:
                        prefix = response_content[:102400].decode("utf-8", errors="replace")
                        response_body_content = f"{prefix}\n[Content Truncated: {len(response_content)} bytes total]"
                except UnicodeDecodeError:
                    response_body_content = base64.b64encode(response_content).decode("utf-8")

            request_headers_dict = dict(flow.request.headers)
            request_headers_json_str = json.dumps(request_headers_dict, ensure_ascii=False)

            response_headers_dict = dict(flow.response.headers)
            response_headers_json_str = json.dumps(response_headers_dict, ensure_ascii=False)

            timestamp = int(flow.request.timestamp_start)
            latency = (
                (flow.response.timestamp_end - flow.request.timestamp_start)
                if flow.response.timestamp_end and flow.request.timestamp_start
                else 0.0
            )
            process_name, process_id = self._resolve_process_info(flow)

            log_entry = {
                "id": None,
                "timestamp": timestamp,
                "method": flow.request.method,
                "url": flow.request.url,
                "host": host,
                "path": path,
                "queryParams": query_params_json_str,
                "requestSize": len(flow.request.content) if flow.request.content else 0,
                "responseSize": len(flow.response.content) if flow.response.content else 0,
                "statusCode": flow.response.status_code,
                "latency": latency,
                "requestHeaders": request_headers_json_str,
                "responseHeaders": response_headers_json_str,
                "requestBodyContent": request_body_content,
                "responseBodyContent": response_body_content,
                "trafficCategory": "Unknown",
                "processName": process_name,
                "processId": process_id,
            }

            print(json.dumps(log_entry, ensure_ascii=False), flush=True)
        except Exception as exc:
            print(f"Error in mitmproxy addon: {exc}", file=sys.stderr, flush=True)


addons = [
    SnifLeafInspector()
]

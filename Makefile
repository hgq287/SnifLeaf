.PHONY: rust-test rust-build rust-build-universal xcodeproj build-debug build-release test clean

DEVELOPER_DIR ?= /Applications/Xcode.app/Contents/Developer
TEST_SCHEMES = SnifLeafDomainTests SnifLeafApplicationTests SnifLeafCoreTests SharedTests SnifLeaf-macOSTests

rust-test:
	cd snifleaf-core && cargo test --locked

rust-build:
	./scripts/build-rust-core.sh --debug

rust-build-universal:
	./scripts/build-rust-core.sh --release --universal

xcodeproj:
	xcodegen generate

build-debug:
	DEVELOPER_DIR=$(DEVELOPER_DIR) xcodebuild build \
	  -project SnifLeaf.xcodeproj \
	  -scheme SnifLeaf-macOS \
	  -configuration Debug \
	  -destination 'platform=macOS' \
	  CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO

build-release:
	DEVELOPER_DIR=$(DEVELOPER_DIR) xcodebuild clean build \
	  -project SnifLeaf.xcodeproj \
	  -scheme SnifLeaf-macOS \
	  -configuration Release \
	  -destination 'platform=macOS' \
	  CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO

test: rust-test
	for scheme in $(TEST_SCHEMES); do \
	  DEVELOPER_DIR=$(DEVELOPER_DIR) xcodebuild test \
	    -project SnifLeaf.xcodeproj \
	    -scheme "$$scheme" \
	    -configuration Debug \
	    -destination 'platform=macOS' \
	    CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO || exit 1; \
	done

clean:
	rm -rf snifleaf-core/build build TestResults

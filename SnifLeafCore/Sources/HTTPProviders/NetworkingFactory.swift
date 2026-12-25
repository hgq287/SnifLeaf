//
//  NetworkingFactory.swift
//  SnifLeafCore
//
//  Created by Hg Q. on 10/15/19.
//

import Foundation

open class NetworkingFactory: INetworkingFactory {
    public init() {}

    public func alamofireManager() -> IHTTPManager {
        return AlamofireManager()
    }
}

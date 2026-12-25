import CFNetwork
import Foundation

public enum ProxyType: String, Codable, CaseIterable, Sendable {
    case http
    case socks5
}

public struct ProxyConfiguration: Codable, Equatable, Sendable {
    public var enabled: Bool
    public var type: ProxyType
    public var host: String
    public var port: Int
    public var bypassStreams: Bool

    public init(
        enabled: Bool = false,
        type: ProxyType = .http,
        host: String = "",
        port: Int = 8080,
        bypassStreams: Bool = false
    ) {
        self.enabled = enabled
        self.type = type
        self.host = host
        self.port = port
        self.bypassStreams = bypassStreams
    }
}

public enum HTTPTransportFactory {
    public static func makeSession(
        proxy: ProxyConfiguration? = nil,
        timeout: TimeInterval = 15,
        resourceTimeout: TimeInterval = 30
    ) -> URLSession {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = resourceTimeout
        config.httpMaximumConnectionsPerHost = 16
        config.requestCachePolicy = .useProtocolCachePolicy

        if let proxy = proxy, proxy.enabled, !proxy.host.isEmpty, (1...65535).contains(proxy.port) {
            var proxyDict: [AnyHashable: Any] = [:]
            switch proxy.type {
            case .http:
                proxyDict[kCFNetworkProxiesHTTPEnable] = 1
                proxyDict[kCFNetworkProxiesHTTPProxy] = proxy.host
                proxyDict[kCFNetworkProxiesHTTPPort] = proxy.port
                proxyDict["HTTPSEnable"] = 1
                proxyDict["HTTPSProxy"] = proxy.host
                proxyDict["HTTPSPort"] = proxy.port
            case .socks5:
                proxyDict["SOCKSEnable"] = 1
                proxyDict["SOCKSProxy"] = proxy.host
                proxyDict["SOCKSPort"] = proxy.port
            }
            config.connectionProxyDictionary = proxyDict
        }

        return URLSession(configuration: config)
    }
}

import Foundation
import MiyuvoNetwork
import Network

/// AVPlayer expects live audio as an open-ended HTTP response. This relay
/// only accepts a random, item-specific path on loopback and streams a fixed
/// station. The client cannot supply a destination or upstream headers.
final class RadioStream: NSObject, URLSessionDataDelegate, @unchecked Sendable {
  private let listener: NWListener
  private let path = "/\(UUID().uuidString).mp3"
  private let station: URL
  private var session: URLSession!
  private var connections: [Int: NWConnection] = [:]
  private var pending: [ObjectIdentifier: NWConnection] = [:]
  private var ready: ((URL?) -> Void)?
  private var stopped = false

  init(station: URL, route: NetworkRoute) throws {
    self.station = station
    let parameters = NWParameters.tcp
    parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
    listener = try NWListener(using: parameters)
    super.init()
    session = URLSession(configuration: route.configuration(), delegate: self, delegateQueue: .main)
  }

  func start(_ callback: @escaping (URL?) -> Void) {
    ready = callback
    listener.stateUpdateHandler = { [weak self] state in
      guard let self, !self.stopped else { return }
      switch state {
      case .ready:
        if let port = self.listener.port {
          self.ready?(URL(string: "http://127.0.0.1:\(port.rawValue)\(self.path)"))
        } else {
          self.ready?(nil)
        }
      case .failed: self.ready?(nil)
      default: return
      }
      self.ready = nil
    }
    listener.newConnectionHandler = { [weak self] connection in
      guard let self, !self.stopped, self.connections.count + self.pending.count < 6
      else {
        connection.cancel()
        return
      }
      let key = ObjectIdentifier(connection)
      self.pending[key] = connection
      connection.start(queue: .main)
      self.read(connection, Data())
      DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
        self?.pending.removeValue(forKey: key)?.cancel()
      }
    }
    listener.start(queue: .main)
  }

  private func read(_ connection: NWConnection, _ prefix: Data) {
    connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) {
      [weak self] data, _, done, error in
      guard let self, !self.stopped else {
        connection.cancel()
        return
      }
      let key = ObjectIdentifier(connection)
      let bytes = prefix + (data ?? Data())
      let headers = String(decoding: bytes, as: UTF8.self)
      if !headers.contains("\r\n\r\n"), !done, error == nil, bytes.count < 8192 {
        self.read(connection, bytes)
        return
      }
      guard self.pending.removeValue(forKey: key) != nil, error == nil,
        headers.hasPrefix("GET \(self.path) HTTP/1."), headers.contains("\r\n\r\n")
      else {
        connection.cancel()
        return
      }
      let task = self.session.dataTask(with: URLRequest(url: self.station, timeoutInterval: 14))
      let id = task.taskIdentifier
      self.connections[id] = connection
      connection.stateUpdateHandler = { [weak self, weak task] state in
        switch state {
        case .failed, .cancelled:
          self?.connections[id] = nil
          task?.cancel()
        default: break
        }
      }
      task.resume()
    }
  }

  func urlSession(
    _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
  ) {
    guard let connection = connections[dataTask.taskIdentifier],
      let response = response as? HTTPURLResponse, response.statusCode == 200,
      response.mimeType?.hasPrefix("audio/") == true
    else {
      completionHandler(.cancel)
      return
    }
    let type = response.mimeType == "audio/aac" ? "audio/aac" : "audio/mpeg"
    let headers =
      "HTTP/1.1 200 OK\r\nContent-Type: \(type)\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
    connection.send(
      content: Data(headers.utf8),
      completion: .contentProcessed { error in
        completionHandler(error == nil ? .allow : .cancel)
      })
  }

  func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
    guard let connection = connections[dataTask.taskIdentifier] else {
      dataTask.cancel()
      return
    }
    dataTask.suspend()
    connection.send(
      content: data,
      completion: .contentProcessed { error in
        if error == nil { dataTask.resume() } else { dataTask.cancel() }
      })
  }

  func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
    connections.removeValue(forKey: task.taskIdentifier)?.cancel()
  }

  func stop() {
    stopped = true
    ready = nil
    listener.cancel()
    session.invalidateAndCancel()
    for connection in Array(connections.values) + Array(pending.values) { connection.cancel() }
    connections.removeAll()
    pending.removeAll()
  }
}

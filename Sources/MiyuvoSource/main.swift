import CryptoKit
import Foundation
import JavaScriptCore
import MiyuvoNetwork

typealias Fields = [String: Any]

private enum Host {
  static func webURL(_ text: String) -> URL? {
    guard text.utf8.count < 16384, let url = URL(string: text),
      ["https", "http"].contains(url.scheme?.lowercased() ?? ""),
      url.host != nil, url.user == nil, url.password == nil
    else { return nil }
    return url
  }

  static func worker() -> Never {
    guard let data = try? FileHandle.standardInput.readToEnd(),
      let payload = try? JSONSerialization.jsonObject(with: data) as? Fields,
      let scriptInfo = payload["scriptInfo"] as? [String: String],
      let code = scriptInfo["rawScript"], let platform = payload["platform"] as? String,
      let quality = payload["quality"] as? String, let metadata = payload["metadata"] as? String,
      let ctx = JSContext()
    else { exit(2) }
    var route = NetworkRoute()
    if let value = payload["network"] {
      guard let bytes = try? JSONSerialization.data(withJSONObject: value),
        let decoded = try? JSONDecoder().decode(NetworkRoute.self, from: bytes), decoded.valid
      else { exit(2) }
      route = decoded
    }
    let session = URLSession(configuration: route.configuration())
    var networkFailed = false
    var statuses = Set<Int>()
    var selected = ""
    var alternatives = [String]()
    var standard = false
    let initializeOnly = payload["initializeOnly"] as? Bool == true
    let lyricsOnly = payload["lyricsOnly"] as? Bool == true
    var supportsLyrics = false
    let begin: @convention(block) (String, [String], Bool, Bool) -> Void = {
      type, sources, lower, lyrics in
      supportsLyrics = lyrics
      selected = String(type.prefix(32))
      let supported = initializeOnly ? ["kw", "wy", "kg", "tx", "mg"] : ["kw", "wy"]
      alternatives = supported.filter { sources.contains($0) }
      standard = lower
      statuses.removeAll()
      networkFailed = false
    }
    func complete(_ status: Int32, url: URL? = nil, lyrics: String? = nil) -> Never {
      // A running 0.3.0 player can still launch this helper after an in-place update.
      if payload["structuredReply"] as? Bool != true {
        if let url {
          FileHandle.standardOutput.write(Data(url.absoluteString.utf8))
        } else if status == 5 {
          exit(alternatives.contains("kw") ? 5 : 6)
        } else if let code = statuses.sorted().first(where: { (400...599).contains($0) }) {
          FileHandle.standardOutput.write(Data(String(code).utf8))
        } else if networkFailed {
          exit(7)
        }
        exit(status)
      }
      var result: Fields = [
        "quality": selected, "platforms": alternatives, "standard": standard,
        "statuses": statuses.sorted(), "networkFailed": networkFailed,
      ]
      if let lyrics { result["lyrics"] = lyrics }
      if supportsLyrics { result["supportsLyrics"] = true }
      if let url { result["url"] = url.absoluteString }
      if let data = try? JSONSerialization.data(withJSONObject: result) {
        FileHandle.standardOutput.write(data)
      }
      exit(status)
    }
    let finish: @convention(block) (String) -> Void = { text in
      if lyricsOnly {
        guard !text.isEmpty, text.utf8.count <= 256 * 1024 else { complete(3) }
        complete(0, lyrics: text)
      }
      guard let url = webURL(text) else { complete(3) }
      complete(0, url: url)
    }
    let timer: @convention(block) (JSValue, Double) -> Void = { fn, ms in
      DispatchQueue.main.asyncAfter(deadline: .now() + min(18, max(0, ms / 1000))) {
        fn.call(withArguments: [])
      }
    }
    let http: @convention(block) (String, JSValue, JSValue) -> Void = { address, opts, callback in
      guard let url = webURL(address) else {
        callback.call(withArguments: ["Invalid URL", NSNull(), NSNull()])
        return
      }
      let options = opts.toDictionary() as? Fields ?? [:]
      let timeout = (options["timeout"] as? NSNumber)?.doubleValue ?? 12000
      var req = URLRequest(url: url, timeoutInterval: timeout > 0 ? min(timeout / 1000, 15) : 12)
      req.httpMethod = (options["method"] as? String ?? "GET").uppercased()
      if let headers = options["headers"] as? Fields {
        for key in headers.keys {
          req.setValue(
            (headers[key] as? String) ?? (headers[key] as? NSNumber)?.stringValue,
            forHTTPHeaderField: key)
        }
      }
      if let form = options["form"] as? Fields {
        var parts = URLComponents()
        parts.queryItems = form.map {
          URLQueryItem(name: $0.key, value: String(describing: $0.value))
        }
        req.httpBody = parts.percentEncodedQuery?.data(using: .utf8)
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
      } else if let body = options["body"] as? String {
        req.httpBody = Data(body.utf8)
      } else if let body = options["body"], JSONSerialization.isValidJSONObject(body) {
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
      }
      session.dataTask(with: req) { data, response, error in
        DispatchQueue.main.async {
          guard let data, let res = response as? HTTPURLResponse, let final = res.url,
            webURL(final.absoluteString) != nil, data.count < 4_194_304
          else {
            networkFailed = networkFailed || error != nil
            callback.call(withArguments: [
              error?.localizedDescription ?? "Request failed", NSNull(), NSNull(),
            ])
            return
          }
          statuses.insert(res.statusCode)
          let body: Any =
            (try? JSONSerialization.jsonObject(with: data)) ?? String(decoding: data, as: UTF8.self)
          let result: Fields = [
            "statusCode": res.statusCode, "headers": res.allHeaderFields, "body": body,
            "bytes": data.count,
            "statusMessage": HTTPURLResponse.localizedString(forStatusCode: res.statusCode),
          ]
          callback.call(withArguments: [NSNull(), result, body])
        }
      }.resume()
    }
    let reject: @convention(block) (Int32) -> Void = { status in
      complete(status)
    }
    ctx.setObject(begin, forKeyedSubscript: "beginRequest" as NSString)
    ctx.setObject(reject, forKeyedSubscript: "rejectSource" as NSString)
    ctx.exceptionHandler = { _, _ in exit(4) }
    // MD5 is required by legacy LX scripts for compatibility only.
    let md5: @convention(block) (JSValue) -> String = { value in
      let data =
        value.isString
        ? Data(value.toString().utf8)
        : Data((value.toArray() as? [NSNumber] ?? []).map { $0.uint8Value })
      return Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
    let convert: @convention(block) (String, String) -> [NSNumber] = { text, encoding in
      let bytes: Data
      switch encoding.lowercased() {
      case "base64": bytes = Data(base64Encoded: text, options: .ignoreUnknownCharacters) ?? Data()
      case "hex":
        let hex = Array(text.utf8)
        bytes = Data(
          stride(from: 0, to: hex.count - 1, by: 2).compactMap {
            UInt8(String(decoding: hex[$0...$0 + 1], as: UTF8.self), radix: 16)
          })
      default: bytes = Data(text.utf8)
      }
      return bytes.map { NSNumber(value: $0) }
    }
    let stringify: @convention(block) ([NSNumber], String) -> String = { values, encoding in
      let bytes = Data(values.map { $0.uint8Value })
      switch encoding.lowercased() {
      case "base64": return bytes.base64EncodedString()
      case "hex": return bytes.map { String(format: "%02x", $0) }.joined()
      default: return String(decoding: bytes, as: UTF8.self)
      }
    }
    ctx.setObject(md5, forKeyedSubscript: "digestMD5" as NSString)
    ctx.setObject(convert, forKeyedSubscript: "toBytes" as NSString)
    ctx.setObject(stringify, forKeyedSubscript: "fromBytes" as NSString)
    ctx.setObject(finish, forKeyedSubscript: "finish" as NSString)
    ctx.setObject(timer, forKeyedSubscript: "later" as NSString)
    ctx.setObject(http, forKeyedSubscript: "http" as NSString)
    ctx.setObject(
      scriptInfo, forKeyedSubscript: "scriptInfo" as NSString)
    ctx.setObject(platform, forKeyedSubscript: "platform" as NSString)
    ctx.setObject(initializeOnly, forKeyedSubscript: "initializeOnly" as NSString)
    ctx.setObject(lyricsOnly, forKeyedSubscript: "lyricsOnly" as NSString)
    ctx.setObject(quality, forKeyedSubscript: "quality" as NSString)
    ctx.setObject(metadata, forKeyedSubscript: "metadata" as NSString)
    ctx.evaluateScript(
      """
      var window=globalThis, global=globalThis;
      var console={};
      for (const method of ['log','info','warn','error','debug','group','groupEnd','groupCollapsed',
                            'trace','time','timeEnd','timeLog','table','assert','clear','dir','count','countReset'])
        console[method]=()=>{};
      var pending=new Set(), seq=0;
      function setTimeout(fn,ms,...args){
        let key=++seq; pending.add(key);
        later(()=>{if(pending.delete(key))fn(...args)},Number(ms)||0);return key;
      }
      function clearTimeout(key){pending.delete(key)}
      var handler, ready, started=false;
      function startRequest(){
        if (!handler || !ready || started) return;
        started=true;
        const supported=Object.keys(ready.sources||{}).filter(id=>{
          const cap=ready.sources[id];
          return cap && (!cap.actions || cap.actions.includes('musicUrl'));
        });
        if (initializeOnly || !supported.includes(platform)) {
          beginRequest('',supported,false,false);
          return rejectSource(initializeOnly ? 0 : 5);
        }
        const musicInfo=JSON.parse(metadata);
        const caps=ready.sources[platform].qualitys || [];
        const available=musicInfo.qualitys || musicInfo.types;
        const track=Array.isArray(available) ? available.map(q=>q?.type||q).filter(q=>typeof q==='string') : [];
        const common=track.filter(q=>caps.includes(q));
        const types=common.length ? common : (caps.length ? caps : track);
        const order=['flac24bit','flac','320k','128k'];
        const index=order.indexOf(quality);
        const type=types.includes(quality) ? quality :
          order.slice(index+1).find(q=>types.includes(q)) || types[0] || quality;
        const actions=ready.sources[platform].actions;
        const lyrics=Array.isArray(actions) && actions.includes('lyric');
        beginRequest(type,supported,type!=='128k' && (!types.length || types.includes('128k')),lyrics);
        if (lyricsOnly) {
          if (!lyrics) return rejectSource(5);
          Promise.resolve().then(()=>handler({source:platform,action:'lyric',info:{musicInfo}}))
            .then(value=>finish(typeof value==='string' ? value :
              [value?.lyric,value?.tlyric].filter(t=>typeof t==='string').join('\\n')))
            .catch(()=>rejectSource(3));
          return;
        }
        Promise.resolve().then(()=>handler({source:platform,action:'musicUrl',
          info:{type,musicInfo}})).then(url=>finish(typeof url==='string'?url:''))
          .catch(error=>rejectSource(error instanceof TypeError || error instanceof ReferenceError ? 4 : 3));
      }
      var lx={utils:{
          buffer:{from(value,fmt='utf8'){return typeof value==='string'?Uint8Array.from(toBytes(value,fmt)):Uint8Array.from(value)},
                  bufToString(value,fmt='utf8'){return fromBytes(Array.from(value),fmt)}},
          crypto:{md5:value=>digestMD5(typeof value==='string'?value:Array.from(value))}
        },env:'desktop',version:'2.0.0',currentScriptInfo:scriptInfo,
        EVENT_NAMES:{request:'request',inited:'inited',updateAlert:'updateAlert'},
        on(event,cb){if(event==='request'){handler=cb;startRequest()}return Promise.resolve()},
        send(event,data){if(event==='inited'){ready=data;startRequest()}return Promise.resolve()},
        request(url,opts,cb){let cancelled=false;http(url,opts||{},(...a)=>{if(!cancelled)cb(...a)});
          return ()=>{cancelled=true}}
      };
      """)
    // A script may never settle its Promise after an HTTP timeout. Preserve
    // its declared catalog capabilities before the parent terminates it.
    DispatchQueue.main.asyncAfter(deadline: .now() + 12) {
      guard !selected.isEmpty else { return }
      networkFailed = true
      complete(3)
    }
    ctx.evaluateScript("(function(){\n" + code + "\n}).call(globalThis);")
    dispatchMain()
  }
}

Host.worker()

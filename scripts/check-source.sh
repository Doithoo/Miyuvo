#!/bin/bash
# Offline fixture for the signed LX helper. No external requests.
set -euo pipefail
cd "$(dirname "$0")/.."
worker="dist/Miyuvo.app/Contents/Helpers/MiyuvoSource.app/Contents/MacOS/MiyuvoSource"
fixture=$(cat <<'JSON'
{
  "scriptInfo": {
    "name":"Fixture","version":"1",
    "rawScript":"const {on,send,EVENT_NAMES,utils}=lx; if (utils.crypto.md5('abc')!=='900150983cd24fb0d6963f7d28e17f72' || utils.buffer.bufToString(utils.buffer.from('觅悠'),'hex')!=='e8a785e682a0' || lx.currentScriptInfo.version!=='1') throw Error(); on(EVENT_NAMES.request,({info})=>new Promise(resolve=>setTimeout(()=>resolve('https://example.org/'+info.musicInfo.songmid+'/'+info.type+'.mp3'),10)));send(EVENT_NAMES.inited,{sources:{kw:{qualitys:['128k']}}});"
  },
  "structuredReply":true,"platform":"kw","metadata":"{\"songmid\":123}","quality":"320k"
}
JSON
)
# Check both a player left running across an upgrade and the current player.
legacy=$(printf '%s' "$fixture" | sed 's/"structuredReply":true,//' | "$worker")
test "$legacy" = "https://example.org/123/128k.mp3"
reply=$(printf '%s' "$fixture" | "$worker")
url=$(printf '%s' "$reply" | plutil -extract url raw -)
test "$url" = "https://example.org/123/128k.mp3"
echo 'LX source bridge passed.'

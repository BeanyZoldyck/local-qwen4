# usage: python media.py IMAGE.png VIDEO_NAME.mp4 [URL]
# VIDEO_NAME is a file inside --media-path (D:\models\qwen-media\). Prints token usage, reply and wall time.
import json, base64, sys, time, urllib.request
url = sys.argv[3] if len(sys.argv) > 3 else "http://127.0.0.1:9292/v1/chat/completions"
def ask(content):
    body = json.dumps({"messages": [{"role": "user", "content": content}], "model": "qwen4", "max_tokens": 80,
                       "chat_template_kwargs": {"enable_thinking": False}}).encode()
    t = time.time()
    r = json.load(urllib.request.urlopen(urllib.request.Request(url, body, {"Content-Type": "application/json"}), timeout=600))
    print(f"{time.time() - t:.1f}s", r["usage"], "|", (r["choices"][0]["message"].get("content") or "")[:160].replace("\n", " "))
img = base64.b64encode(open(sys.argv[1], "rb").read()).decode()
ask([{"type": "text", "text": "Describe this image briefly."}, {"type": "image_url", "image_url": {"url": "data:image/png;base64," + img}}])
ask([{"type": "text", "text": "Describe this video briefly."}, {"type": "image_url", "image_url": {"url": "file://" + sys.argv[2]}}])

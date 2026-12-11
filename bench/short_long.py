import json, sys, urllib.request, statistics, random
url=sys.argv[1] if len(sys.argv)>1 else "http://127.0.0.1:9292/v1/chat/completions"
def run(msgs, n):
    body=json.dumps({"model":"qwen4","messages":msgs,"max_tokens":n,"temperature":1.0,"top_p":0.95,"top_k":20,"seed":42,
        "chat_template_kwargs":{"enable_thinking":False}}).encode()
    r=json.load(urllib.request.urlopen(urllib.request.Request(url,body,{"Content-Type":"application/json"}),timeout=1800))
    return r["timings"]
prompts = [
 "Write a detailed explanation of how a hash map works, including collision resolution strategies, load factors, and resizing. Use examples.",
 "Write a Python implementation of a red-black tree with insert and delete, with comments.",
 "Tell me a long story about a lighthouse keeper who discovers a strange signal from the sea.",
]
run([{'role':'user','content':'hi'}],16)
short=[]
for p in prompts:
    t=run([{"role":"user","content":p}],512); short.append(t["predicted_per_second"])
random.seed()
words="alpha beta gamma delta river mountain cloud engine paper window garden silver orbit lantern harbor violet".split()
doc=" ".join(random.choice(words) for _ in range(int(sys.argv[2]) if len(sys.argv)>2 else 24000))
t=run([{"role":"user","content":"Here is a document:\n"+doc+"\n\nIgnore the document. Write a detailed explanation of how TCP congestion control works."}],384)
print(f"SHORT {statistics.mean(short):.2f}  ({' '.join(f'{x:.1f}' for x in short)})  LONG ctx={t['prompt_n']} tg={t['predicted_per_second']:.2f} pp={t['prompt_per_second']:.0f}")

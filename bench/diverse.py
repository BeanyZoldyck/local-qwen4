import json, sys, urllib.request, statistics
url=sys.argv[1] if len(sys.argv)>1 else "http://127.0.0.1:9292/v1/chat/completions"
P=["Translate this into French and German, then explain the grammar differences: 'The children who were playing in the garden came inside when it started raining.'",
 "Write a SQL schema for a library system with books, members, loans and fines, then write five analytical queries.",
 "Prove that there are infinitely many primes, then explain the proof of the prime number theorem at a high level.",
 "Write a Rust function that parses an INI file into a HashMap, with error handling and unit tests.",
 "Summarize the causes and consequences of the French Revolution in a structured essay.",
 "Explain how a transformer neural network works, step by step, including attention, positional encoding, and training.",
 "Write a sonnet about autumn in a city, then analyze its meter and rhyme scheme.",
 "Give me a detailed 7-day meal plan for a vegetarian athlete with macros per day."]
r=[]
for p in P:
    body=json.dumps({"model":"qwen4","messages":[{"role":"user","content":p}],"max_tokens":384,"seed":7,"chat_template_kwargs":{"enable_thinking":False}}).encode()
    t=json.load(urllib.request.urlopen(urllib.request.Request(url,body,{"Content-Type":"application/json"}),timeout=900))["timings"]
    r.append(t["predicted_per_second"])
print(f"DIVERSE {statistics.mean(r):.2f}  ({' '.join(f'{x:.0f}' for x in r)})")

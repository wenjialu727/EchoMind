"""Review existing test receipts offline. Does not make model requests."""
from pathlib import Path
from html import escape as esc
import sys
import json

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"Server"))
from examples import CASES, request


def render(directory):
    rows, total_in, total_out = [], 0, 0
    receipts = [json.loads(f.read_bytes()) for f in sorted(directory.glob("*.json"))]
    assert sorted(x["case"] for x in receipts) == list(range(len(CASES)))
    for item in receipts:
        i = item["case"]
        term, text, target = CASES[i]
        reply = item["answer"]
        assert item["model"] == "deepseek-flash" and target == item["expected"]
        total_in += int(item["input"])
        total_out += int(item["output"])
        outcome = reply.get("choice", reply["status"])
        heading = {"translated":"整句翻译", "uncertain":"上下文不足", "suggested":"补充新义",
                   "matched":"匹配候选"}[reply["status"]]
        if term:
            start = request(i)["start"]
            sentence = esc(text[:start]) + "<mark>" + esc(term) + "</mark>" + esc(text[start+len(term):])
        else:
            sentence = esc(text)
        lines = "".join("<p>"+esc(reply[k])+"</p>" for k in ("reason", "translation") if reply.get(k))
        check = "符合预期类别" if target == outcome else "需复核"
        gloss = esc(reply.get("gloss", heading))
        rows.append(f"""<article data-kind="{reply['status']}">
          <div class="bar"><small>{i+1:02d}　{heading}</small><small>{item['seconds']:.2f} s</small></div>
          <blockquote>{sentence}</blockquote><b>{gloss}</b>{lines}
          <details><summary>{check} · 查看对照</summary>
          预期 {esc(target)}　返回 {esc(outcome)}<br>输入 {item['input']}　输出 {item['output']} tokens</details></article>""")
    price = (total_in*2 + total_out*8)/1e6
    page = """<!doctype html><html lang=zh-CN><meta charset=utf-8>
<meta name=viewport content="width=device-width,initial-scale=1">
<title>EchoMind · 语境实测</title>
<style>
*{box-sizing:border-box}body{margin:0;background:#f3f6f1;color:#173c34;font:16px/1.65 system-ui,"Microsoft YaHei",sans-serif}
main{max-width:1040px;margin:0 auto;padding:32px 20px}
header{padding:30px;background:#104d43;color:white;border-radius:24px}
h1{font-size:clamp(24px,4vw,36px);line-height:1.2;margin:10px 0 16px}
header p{color:#ddf1e5;margin:0}header small{color:#aff5d0;letter-spacing:2px}
nav,.bar{display:flex;flex-wrap:wrap;gap:8px}nav{margin:22px 0}
button{padding:10px 16px;cursor:pointer;border:none;border-radius:20px;color:#145443;background:#dfece4;font:inherit}
button[aria-pressed=true]{background:#12574b;color:white}
section{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(360px,100%),1fr));gap:16px}
article{padding:22px 24px;border-radius:20px;background:white}
.bar{justify-content:space-between;color:#537065}
blockquote{margin:12px 0;font:23px/1.4 Georgia,serif}b{font-size:19px;color:#13705b}
mark{background:#d3f3e0;color:#12392e;border-radius:5px}
details,footer{font-size:14px;color:#4c665f}summary{cursor:pointer}a{color:#166a58}footer{margin:20px 0}
</style><main><header><small>ECHOMIND　/　DEEPSEEK FLASH</small>
<h1>同一个词，换一句话会怎样？</h1>
<p>10 次独立服务实测 · 自编英文 · 只读回看，不会再次调用模型。</p></header>
<nav><button data-show="" aria-pressed="true">全部</button><button data-show=matched>候选匹配</button>
<button data-show=suggested>候选缺失</button><button data-show=uncertain>语境不足</button>
<button data-show=translated>整句翻译</button></nav><section>"""
    page += "".join(rows)
    page += f"""</section><footer>共 {total_in:,} 输入、{total_out:,} 输出 tokens。
按<a href="https://api-docs.deepseek.com/zh-cn/quick_start/pricing">官方高峰非缓存价格</a>折算约 ¥{price:.6f}，实际以账单为准。
<br>耗时含本地 HTTP 请求。只核对选义编号和输出类别，译文需人工审阅。这 10 条不能代表总体准确率或手机端服务可用性。</footer>"""
    page += """</main><script>
document.querySelector('nav').onclick=e=>{
const filter=e.target.dataset.show;if(filter===undefined)return
document.querySelectorAll('button').forEach(b=>b.setAttribute('aria-pressed',b.dataset.show===filter))
document.querySelectorAll('article').forEach(a=>a.hidden=!!filter&&a.dataset.kind!==filter)
}
</script></html>"""
    (directory.parent / "context-report.html").write_text(page,encoding="utf8")
    print(len(rows), total_in, total_out, price)


if __name__ == "__main__":
    render(ROOT/"build"/"flash-receipts")

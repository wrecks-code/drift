"""The other machine for tests/qml/clipboard/page.qml, called "laptop": pairs with the code on
stdin through drift-clip-share's own join(), connects, and stays until the page unpairs. It has no
clipboard. Usage: peer.py <drift-clip-share>"""
import asyncio
import importlib.util
import sys
from importlib.machinery import SourceFileLoader

loader = SourceFileLoader("clip_share", sys.argv[1])
tool = importlib.util.module_from_spec(importlib.util.spec_from_loader("clip_share", loader))
loader.exec_module(tool)
tool.own_name = lambda: "laptop"


async def main():
    print("name", await tool.join(sys.stdin.readline()), flush=True)
    pair = tool.load()
    for _ in range(100):
        try:
            reader, _writer = await tool.dial(pair["address"], tool.client_context(pair["id"], bytes.fromhex(pair["key"])))
            break
        except OSError:
            await asyncio.sleep(0.1)
    kind, _data = await tool.receive(reader, tool.LIMIT)
    print("got", kind.decode(), flush=True)

asyncio.run(main())

## 错别字校对

这个 Lua 程序通过调用 ollama ，使用 qwen3 校对文本文件中可能存在的错误字，输出错别字的位置供人工查验。可用于 editplus 等编辑器插件使用。

它依赖命令行程序 curl 调用 ollama 。模型参数写在源码最前。

```
lua proofread.lua text.txt
```

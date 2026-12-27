#!/usr/bin/env bash
# Optional local inference on a disposable simulator host. Never read an API key.
set -euo pipefail
unset DEEPSEEK_API_KEY
export OLLAMA_HOST=127.0.0.1:11554 OLLAMA_NO_CLOUD=1 OLLAMA_KEEP_ALIVE=15m
export OLLAMA_MODELS="$PWD/build/models"
mkdir -p build/ollama
curl -fsSL --max-time 100 --retry 1 https://github.com/ollama/ollama/releases/download/v0.40.26/ollama-darwin.tgz -o build/ollama.tgz
echo "9398294c675959cbe0e01aa87682dc01efd36a38d307eaa7ce1ba4bae040ab3c  build/ollama.tgz" | shasum -a 256 -c -
tar -xzf build/ollama.tgz -C build/ollama
binary=$(find build/ollama -type f -name ollama -print -quit)
test -x "$binary"
"$binary" serve > build/model.out 2>&1 &
echo $! > build/model.pid
for _ in {1..30}; do
  if curl -sf "$OLLAMA_HOST/api/version"; then break; fi
  sleep 1
done
curl -fsS --max-time 220 "http://$OLLAMA_HOST/api/pull" -d '{"model":"qwen2.5:3b","stream":false}' > build/pull.out
curl -fsS --max-time 60 "http://$OLLAMA_HOST/api/generate" -d '{"model":"qwen2.5:3b","stream":false}' > build/warm.out
python3 Server/bridge.py --ollama-port 11554 >build/bridge.out 2>&1 &
echo $! > build/bridge.pid
sleep 1
curl -fsS --max-time 48 -H "Content-Type: application/json" -d '{"mode":"translate","sentence":"The sun is rising."}' http://127.0.0.1:8765/v1/context
echo " PROBE LOCAL MODEL READY"
# Cache the local model's instruction prefix with an unrelated, self-authored example.
curl -fsS --max-time 115 -H "Content-Type: application/json" \
  -d '{"mode":"sense","sentence":"We must address the problem.","term":"address","start":8}' \
  http://127.0.0.1:8765/v1/context >/dev/null || echo 'Local inference warm-up not completed'

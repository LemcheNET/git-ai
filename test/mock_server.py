"""Mock LLM API for the offline tests: Ollama, OpenAI-compatible, OpenVINO Model
Server and Anthropic shapes.

Usage: python3 mock_server.py PORT LOGFILE
Every request is appended to LOGFILE as one JSON line (path, auth headers, body).
A chat request for model "missing" answers 404, for "toolong" 400 (an NPU prompt
over max_prompt_len). Like older OVMS, /v3/models is absent; /v1/config lists models. Replies wrap the text in a
<think> block and a code fence, which git-ai-commit must strip.
"""
import json
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer

LOG = sys.argv[2]


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def send(self, code, obj):
        body = json.dumps(obj).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def record(self, body=None):
        with open(LOG, "a") as f:
            f.write(json.dumps({
                "path": self.path,
                "auth": self.headers.get("Authorization"),
                "xkey": self.headers.get("x-api-key"),
                "version": self.headers.get("anthropic-version"),
                "body": body,
            }) + "\n")

    def do_GET(self):
        self.record()
        if self.path == "/api/tags":
            return self.send(200, {"models": [{"name": "m1:latest"}, {"name": "big:cloud"}]})
        if self.path in ("/v1/models",):
            return self.send(200, {"data": [{"id": "loaded-model"}, {"id": "other"}]})
        if self.path == "/v1/config":
            return self.send(200, {"npu-model": {"model_version_status": [{"state": "AVAILABLE"}]}})
        self.send(404, {"error": "no route"})

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        self.record(body)
        model = body.get("model")
        if model == "missing":
            return self.send(404, {"error": {"message": "model not found"}})
        if model == "toolong":
            return self.send(400, {"error": "Prompt is too long"})
        text = "<think>hmm</think>\n```\nfeat: subject from %s\n\nBody for %s\n```" % (self.path, model)
        if self.path == "/api/chat":
            return self.send(200, {"message": {"content": text}})
        if self.path in ("/v1/chat/completions", "/v3/chat/completions"):
            return self.send(200, {"choices": [{"message": {"content": text}}]})
        if self.path == "/v1/messages":
            return self.send(200, {"content": [{"type": "thinking", "thinking": "x"},
                                               {"type": "text", "text": text}]})
        self.send(404, {"error": "no route"})


HTTPServer(("127.0.0.1", int(sys.argv[1])), Handler).serve_forever()

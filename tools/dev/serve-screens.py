"""source/ と styles/ だけを localhost で配信する、画面確認用のサーバー。

使い方（プロジェクトのルートで）: python -I -B tools/dev/serve-screens.py [ポート]
プロジェクト直下を丸ごと配信すると .env などが読めるため、配信先を 2 フォルダに限る。
"""
import html
import os
import re
import sys
from http import HTTPStatus
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from io import BytesIO
from urllib.parse import quote, unquote

HOST = "127.0.0.1"
DEFAULT_PORT = 8125
ALLOWED_DIRS = ("source", "styles")
ROOT = os.path.realpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))


# 鍵・証明書・認証情報の名前。秘密の語はデータ系の拡張子か拡張子なしだけを対象にする（secretary.js などは返す）
SECRET_NAME = re.compile(
    r"\.(pem|key|pfx|p12|crt|cer|kdbx|ppk)$"
    r"|^id_(rsa|dsa|ecdsa|ed25519)"
    r"|^env\.json$"
    r"|(secret|credential)[^.]*(\.[^.]+)*\.(json|ya?ml|xml|env|txt|ini|properties|config|toml|csv)$"
    r"|^(secrets?|credentials)$"
)


def is_hidden(name):
    """ドットで始まる名前、.env 系、鍵・秘密ファイルは返さない。"""
    lowered = name.lower()
    return lowered.startswith(".") or ".env" in lowered or SECRET_NAME.search(lowered) is not None


def resolve(parts):
    """URL の区切りごとの名前を実パスにする。配信してはいけないものは None。"""
    if not parts or parts[0] not in ALLOWED_DIRS:
        return None
    # "\" と ":"（ドライブ指定・代替データストリーム）は、区切りを越える指定に使えるので拒否する
    if any(is_hidden(p) or "\\" in p or ":" in p or "\0" in p for p in parts):
        return None
    base = os.path.join(ROOT, parts[0])
    # realpath でリンク・ジャンクション・8.3 短縮名を解決してから、もう一度確かめる
    real = os.path.realpath(os.path.join(ROOT, *parts))
    real_base = os.path.realpath(base)
    if os.path.normcase(real_base) != os.path.normcase(base):
        return None
    if real != real_base:
        if not os.path.normcase(real).startswith(os.path.normcase(real_base + os.sep)):
            return None
        if any(is_hidden(p) for p in real[len(real_base) + 1:].split(os.sep)):
            return None
    return real


def screen_list():
    """トップページに出す HTML の一覧。"""
    links = []
    for top in ALLOWED_DIRS:
        for folder, dirs, files in os.walk(os.path.join(ROOT, top)):
            dirs[:] = sorted(d for d in dirs if not is_hidden(d) and d != "node_modules")
            for name in sorted(files):
                if name.lower().endswith((".html", ".htm")) and not is_hidden(name):
                    url = os.path.relpath(os.path.join(folder, name), ROOT).replace(os.sep, "/")
                    links.append('<li><a href="/%s">%s</a></li>' % (quote(url), html.escape(url)))
    return '<!doctype html><meta charset="utf-8"><title>screens</title><ul>%s</ul>' % "".join(links)


class Handler(SimpleHTTPRequestHandler):
    def send_head(self):
        # 別のホスト名が 127.0.0.1 を指す形（DNS rebinding）の読み取りを断る
        port = self.server.server_address[1]
        if self.headers.get("Host") not in ("%s:%d" % (HOST, port), "localhost:%d" % port):
            self.send_error(HTTPStatus.FORBIDDEN)
            return None

        url_path = self.path.split("?", 1)[0].split("#", 1)[0]
        decoded = unquote(url_path)
        if decoded == "/":
            body = screen_list().encode("utf-8")
            return self.reply(BytesIO(body), "text/html; charset=utf-8", len(body))

        parts = [p for p in decoded.split("/") if p]
        real = resolve(parts)
        if real and os.path.isdir(real):
            if not decoded.endswith("/"):
                self.send_response(HTTPStatus.MOVED_PERMANENTLY)
                self.send_header("Location", "/" + quote("/".join(parts)) + "/")
                self.send_header("Content-Length", "0")
                self.end_headers()
                return None
            real = resolve(parts + ["index.html"])
        if not real or not os.path.isfile(real):
            self.send_error(HTTPStatus.NOT_FOUND)
            return None
        f = open(real, "rb")
        return self.reply(f, self.guess_type(real), os.fstat(f.fileno()).st_size)

    def reply(self, body, content_type, length):
        self.send_response(HTTPStatus.OK)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(length))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        return body

    def log_request(self, code="-", size="-"):
        # クエリ文字列はログに残さない
        self.log_message('%s %s %s', self.command, self.path.split("?", 1)[0], int(code))


def main():
    port = int(sys.argv[1]) if len(sys.argv) > 1 else DEFAULT_PORT
    with ThreadingHTTPServer((HOST, port), Handler) as server:
        print("http://%s:%d/  (%s)" % (HOST, port, ", ".join(ALLOWED_DIRS)), flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass


if __name__ == "__main__":
    main()

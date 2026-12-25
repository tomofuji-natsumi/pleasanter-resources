# ===============================
# jsdelivr キャッシュ purge スクリプト
# ===============================
# 何を: push 後に、変更したファイルの jsdelivr キャッシュを削除する。
# なぜ: jsdelivr は @main のような branch 指定でも約12時間キャッシュするため、
#       push 直後は古い内容が配信される。purge API で即時反映させる。
# 根拠: https://purge.jsdelivr.net/gh/<user>/<repo>@<branch>/<path> へ GET すると
#       status "finished" の JSON が返ることを実機で確認済み（2026-12-08）。
# 送信内容: 公開リポジトリのパスのみ。個人情報は含まない。
#
# 使い方:
#   python tools/purge_jsdelivr.py css/custom_common.css js/common/icon.js

import json
import sys
import urllib.error
import urllib.request

REPO = "tomofuji-natsumi/pleasanter-resources"
BRANCH = "main"
PURGE_BASE = "https://purge.jsdelivr.net/gh"
USER_AGENT = "pleasanter-cache-purge/1.0"


def purge(path):
    """1ファイル分の purge を送り、結果の status を返す。"""
    url = f"{PURGE_BASE}/{REPO}@{BRANCH}/{path.lstrip('/')}"
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    try:
        with urllib.request.urlopen(req, timeout=30) as res:
            body = json.loads(res.read().decode("utf-8"))
            return body.get("status", "unknown")
    except (urllib.error.URLError, ValueError) as e:
        print(f"[purge] 失敗: {path} ({e})", file=sys.stderr)
        return "error"


def main(argv):
    if not argv:
        print("使い方: python tools/purge_jsdelivr.py <path> [<path> ...]", file=sys.stderr)
        return 2
    failed = 0
    for path in argv:
        status = purge(path)
        print(f"{status}\t{path}")
        if status != "finished":
            failed += 1
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

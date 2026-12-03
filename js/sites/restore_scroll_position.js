// ===============================
// 一覧から戻った際のスクロール位置復元
//
// 一覧画面（#Grid）のスクロール位置をURLごとにsessionStorageへ保存し、
// 詳細画面等から一覧に戻ってきた際、離れる前の位置まで自動でスクロールする。
// ===============================
(function () {
    'use strict';

    var STORAGE_PREFIX = 'gridScrollPosition:';

    if (window.__restoreScrollPositionBound) { return; }
    window.__restoreScrollPositionBound = true;

    function storageKey() {
        return STORAGE_PREFIX + location.pathname + location.search;
    }

    // 復元完了までは保存を止める。読み込み直後の仮スクロール位置で保存値が上書きされるのを防ぐ
    var restoring = true;
    function endRestore() { restoring = false; }

    function saveScrollPosition() {
        if (restoring) { return; }
        if (!$('#Grid').length) { return; }
        try {
            sessionStorage.setItem(storageKey(), String(window.scrollY));
        } catch (e) { /* プライベートモード等でsessionStorageが使えない場合は無視 */ }
    }

    function restoreScrollPosition() {
        if (!$('#Grid').length) { return; }

        // バリデーションエラー誘導（scroll_to_error.js）との競合を避けるため、
        // エラー表示中はスクロール位置の復元を行わない
        if ($('label.error:visible').length) { endRestore(); return; }

        var saved;
        try {
            saved = sessionStorage.getItem(storageKey());
        } catch (e) {
            endRestore();
            return;
        }
        if (saved === null) { endRestore(); return; }

        var top = parseInt(saved, 10);
        if (isNaN(top)) { endRestore(); return; }

        // pjax完了直後はレイアウト確定前のことがあり、1回のrAFでは文書の高さが
        // まだ足りずscrollToが暗黙にクランプされ復元位置がずれることがある（断続再現型）。
        // 数フレームに渡り、目標位置までスクロール可能になるまでリトライする
        var RETRY_FRAMES = 180;
        var attempt = 0;
        function tryRestore() {
            window.scrollTo(0, top);
            attempt++;
            var reachedTarget = Math.abs(window.scrollY - top) < 1;
            // 行の描画で文書の高さが後から伸びるため、到達可能かどうかでは打ち切らない。
            // 目標に届くか上限フレーム（約3秒）まで再試行する
            if (!reachedTarget && attempt < RETRY_FRAMES) {
                window.requestAnimationFrame(tryRestore);
            } else {
                endRestore();
            }
        }
        window.requestAnimationFrame(tryRestore);
    }

    // プログラムによるスクロール（Pleasanter側の描画後の位置合わせ等）で保存値を
    // 上書きしないよう、直近のユーザー操作があった場合だけscrollを保存する
    var USER_INPUT_WINDOW_MS = 1000;
    var lastInputAt = 0;
    $(window).on('wheel touchmove keydown mousedown', function () {
        lastInputAt = Date.now();
    });

    // scrollイベントは高頻度で発火するため、rAFで間引く
    var ticking = false;
    $(window).on('scroll', function () {
        if (ticking) { return; }
        ticking = true;
        window.requestAnimationFrame(function () {
            if (Date.now() - lastInputAt < USER_INPUT_WINDOW_MS) {
                saveScrollPosition();
            }
            ticking = false;
        });
    });

    // pjaxで別画面へ離れる直前の位置を確実に保存する
    $(document).on('pjax:send', saveScrollPosition);
    $(window).on('beforeunload', saveScrollPosition);

    $(document).on('pjax:complete', restoreScrollPosition);

    // フル再読み込み（$p.transitionのlocation.href遷移）では、スクリプト評価時点で
    // #Gridがまだ描画されていないことがある。#Gridが現れるまで監視して復元する。
    // 現れない画面で監視が残らないよう、一定時間で打ち切る
    var WAIT_GRID_TIMEOUT_MS = 5000;
    function restoreWhenGridReady() {
        if ($('#Grid').length) {
            restoreScrollPosition();
            return;
        }
        var observer = new MutationObserver(function () {
            if (!$('#Grid').length) { return; }
            observer.disconnect();
            clearTimeout(timer);
            restoreScrollPosition();
        });
        var timer = setTimeout(function () { observer.disconnect(); endRestore(); }, WAIT_GRID_TIMEOUT_MS);
        observer.observe(document.body || document.documentElement, { childList: true, subtree: true });
    }
    restoreWhenGridReady();
})();

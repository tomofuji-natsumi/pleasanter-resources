// ===============================
// Pleasanter アイコン適用スクリプト
// ===============================
(function () {
    "use strict";

    // このファイルは画面遷移のたびに再取得・再評価されるため、IIFEを抜けるたびに
    // pjax:complete ハンドラとMutationObserverが積み重なってしまう。
    // once（js/common/utils.js）で多重登録を防ぐ（既存インスタンスの WeakSet「applied」も
    // 新インスタンスには引き継がれないため、二重登録を防ぐことで二重挿入も防ぐ）。
    window.once("icon", function () {

    // ===============================
    // 1. アイコンマップ定義
    //    各エントリは { s: selector, c: color, i: icon } の形式
    //    color: "display" | "primary" | "dark" | "light" | "danger" |
    //           "execute" | "confirm" | "approve" | "notify" | "output" | "extra"
    // ===============================
    const ICON_DEFS = [

        // --- 共通（先頭に置く） ---
        // applyIcons は先に一致した定義を優先する（適用済み要素は後続を無視）。
        // #OpenCopyDialogCommand 等の primary 定義にも同じ data-icon が付くため、
        // （コピー: ui-icon-copy / インポート: ui-icon-arrowreturnthick-1-e / エクスポート: -1-w）
        // 色を統一するには primary 定義より前に置く必要がある。
        { s: "[data-icon='ui-icon-copy']",                                              c: "confirm", i: "content_copy" },
        { s: "[data-icon='ui-icon-arrowreturnthick-1-e']",                              c: "confirm", i: "move_to_inbox" },
        { s: "[data-icon='ui-icon-arrowreturnthick-1-w']",                              c: "output",  i: "table_view" },

        // --- display ---
        { s: "#ReduceGuides",                                                           c: "display", i: "expand_more" },
        { s: "#ReduceAggregations",                                                     c: "display", i: "expand_more" },
        { s: "#ReduceViewFilters",                                                      c: "display", i: "expand_more" },
        { s: "#ExpandGuides",                                                           c: "display", i: "chevron_right" },
        { s: "#ExpandAggregations",                                                     c: "display", i: "chevron_right" },
        { s: "#ExpandViewFilters",                                                      c: "display", i: "chevron_right" },
        { s: "#CopyDirectUrlToClipboard",                                               c: "display", i: "share" },

        // --- primary ---
        { s: "#OpenAnalyPartDialog",                                                    c: "primary", i: "add" },
        { s: "#AnalyPartDialog [data-icon='ui-icon-disk']",                             c: "primary", i: "add" },
        { s: "#OpenSiteTitleDialog",                                                    c: "primary", i: "add_ad" },
        { s: "#CreateByTemplate",                                                       c: "primary", i: "add_ad" },
        { s: "#CreateCommand",                                                          c: "primary", i: "add_ad" },
        { s: "[aria-describedby='ExportSitePackageDialog'] #IncludeData",               c: "primary", i: "add_box" },
        { s: "#PermissionsDialog [data-icon='ui-icon-disk']",                           c: "primary", i: "update" },
        { s: "#UpdateDashboardPartLayouts",                                             c: "primary", i: "update" },
        { s: "#UpdateCommand",                                                          c: "primary", i: "update" },
        { s: "#OpenCopyDialogCommand",                                                  c: "primary", i: "content_copy" },
        { s: "#OutgoingMails_Send",                                                     c: "primary", i: "outgoing_mail" },
        { s: "#EditOutgoingMail",                                                       c: "primary", i: "outgoing_mail" },
        { s: "#ImportUserTemplateDialog [data-icon='ui-icon-arrowreturnthick-1-e']",    c: "primary", i: "file_open" },
        { s: "#ImportSitePackageDialog [data-icon='ui-icon-arrowreturnthick-1-e']",     c: "primary", i: "file_open" },
        { s: "#EditImportSettings",                                                     c: "primary", i: "file_open" },
        { s: "#DoImport",                                                               c: "primary", i: "file_open" },
        { s: "#ReferenceCopyCommand",                                                   c: "primary", i: "file_copy" },
        { s: "#SitePackageForm [data-icon='ui-icon-arrowreturnthick-1-w']",             c: "primary", i: "file_export" },
        { s: "#OpenExportSelectorDialogCommand",                                        c: "primary", i: "file_export" },
        { s: "#ExportCrosstabCommand",                                                  c: "primary", i: "file_export" },
        { s: "#DoExport",                                                               c: "primary", i: "file_export" },
        { s: "#DropDownSearchDialogForm [data-icon='ui-icon-disk']",                    c: "primary", i: "check" },
        { s: "#DateRangeOK",                                                            c: "primary", i: "check" },
        { s: ".nav-site.to-parent a",                                                   c: "primary", i: "arrow_left" },
        { s: "#FieldSetRecordAccessControlEditor [data-confirm='ConfirmRestore']",      c: "primary", i: "restore_page" },
        { s: "#FieldSetHistories [data-action='RestoreFromHistory']",                   c: "primary", i: "restore_page" },
        { s: "#ViewModeContainer [data-confirm='ConfirmRestore']",                      c: "primary", i: "restore_page" },

        // --- dark ---
        { s: "[aria-describedby='ImportSitePackageDialog'] [data-icon='ui-icon-cancel']", c: "dark", i: "close" },
        { s: "#ExportSitePackageDialog [data-icon='ui-icon-cancel']:not(#ExcludeData)", c: "dark", i: "close" },
        { s: "#ImportUserTemplateDialog [data-icon='ui-icon-cancel']",                  c: "dark", i: "close" },
        { s: "#DropDownSearchDialogForm [data-icon='ui-icon-cancel']",                  c: "dark", i: "close" },
        { s: "#ImportSettingsDialog [data-icon='ui-icon-cancel']",                      c: "dark", i: "close" },
        { s: "#ExportSelectorDialog [data-icon='ui-icon-cancel']",                      c: "dark", i: "close" },
        { s: "#PermissionsDialog [data-icon='ui-icon-cancel']",                         c: "dark", i: "close" },
        { s: "#SiteTitleDialog [data-icon='ui-icon-cancel']",                           c: "dark", i: "close" },
        { s: "#AnalyPartDialog [data-icon='ui-icon-cancel']",                           c: "dark", i: "close" },
        { s: "#OutgoingMails_Cancel",                                                   c: "dark", i: "close" },
        { s: "#DateRangeCancel",                                                        c: "dark", i: "close" },
        { s: "#MainCommands [data-action='SiteMenu']",                                  c: "dark", i: "arrow_circle_left" },
        { s: "#GoBack",                                                                 c: "dark", i: "arrow_circle_left" },
        { s: "#ExcludeData",                                                            c: "dark", i: "indeterminate_check_box" },

        // --- light ---
        { s: "#OpenPermissionsDialog",                                                  c: "light", i: "settings" },
        { s: "#EditTemplateButton",                                                     c: "light", i: "settings" },
        { s: "#FieldSetRecordAccessControlEditor [data-icon='ui-icon-search']",         c: "light", i: "search" },
        { s: "#DropDownSearchDialogForm [data-icon='ui-icon-search']",                  c: "light", i: "search" },
        { s: ".template-selectable [data-icon='ui-icon-search']",                       c: "light", i: "search" },
        { s: "#AddTemplateButton",                                                      c: "light", i: "file_open" },
        { s: "#ViewFilters_Reset",                                                      c: "light", i: "refresh" },
        { s: "#Reload",                                                                 c: "light", i: "refresh" },
        { s: "#DeleteTemplateButton",                                                   c: "light", i: "delete" },
        { s: "#ToEnableAllDropDownSearchResults",                                       c: "light", i: "keyboard_double_arrow_left" },
        { s: "#ToEnableDropDownSearchResults",                                          c: "light", i: "keyboard_arrow_left" },
        { s: "#ToEnableExportSites",                                                    c: "light", i: "keyboard_arrow_left" },
        { s: "#AddPermissions",                                                         c: "light", i: "keyboard_arrow_left" },
        { s: "#Previous",                                                               c: "light", i: "arrow_left" },
        { s: "#ToDisableAllDropDownSearchResults",                                      c: "light", i: "keyboard_double_arrow_right" },
        { s: "#ToDisableDropDownSearchResults",                                         c: "light", i: "keyboard_arrow_right" },
        { s: "#ToDisableExportSites",                                                   c: "light", i: "keyboard_arrow_right" },
        { s: "#DeletePermissions",                                                      c: "light", i: "keyboard_arrow_right" },
        { s: "#Next",                                                                   c: "light", i: "arrow_right" },
        { s: "#OutgoingMails_AddTo",  c: "light", i: "person" },
        { s: "#OutgoingMails_AddCc",  c: "light", i: "person" },
        { s: "#OutgoingMails_AddBcc", c: "light", i: "person" },
        { s: "#DateRangeClear",       c: "light", i: "backspace" },
        { s: "#DateRangeToday",       c: "light", i: "today" },
        { s: "#DateRangeThisMonth",   c: "light", i: "calendar_month" },
        { s: "#DateRangeThisYear",    c: "light", i: "event" },

        // --- danger ---
        { s: "#FieldSetRecordAccessControlEditor [data-confirm='ConfirmPhysicalDelete']", c: "danger", i: "delete" },
        { s: "#ViewModeContainer [data-confirm='ConfirmPhysicalDelete']",               c: "danger", i: "delete" },
        { s: "#FieldSetHistories [data-confirm='ConfirmPhysicalDelete']",               c: "danger", i: "delete" },
        { s: "#ImageLibBody [data-confirm='ConfirmDelete']",                            c: "danger", i: "delete" },
        { s: "#BulkDeleteCommand",                                                      c: "danger", i: "delete" },
        { s: "#DeleteCommand",                                                          c: "danger", i: "delete" },
        { s: "#OpenDeleteSiteDialogCommand",                                            c: "danger", i: "globe_2_cancel" },

        
        // --- execute ---

        // --- confirm ---

        // --- approve ---

        // --- notify ---

        // --- output ---

        // --- extra ---

    ];

    // color → CSSクラス名の対応
    const CLASS_MAP = {
        display: "display-material-icons",
        primary: "primary-material-icons",
        dark:    "dark-material-icons",
        light:   "light-material-icons",
        danger:  "danger-material-icons",

        execute: "execute-material-icons",
        confirm: "confirm-material-icons",
        approve: "approve-material-icons",
        notify:  "notify-material-icons",
        output:  "output-material-icons",
        extra:   "extra-material-icons",
    };

    // ===============================
    // 2. 適用済み要素の管理（WeakSet）
    // ===============================
    const applied = new WeakSet();

    // ===============================
    // 3. span 生成ヘルパー
    // ===============================
    function createIconSpan(cssClass, iconName) {
        const span = document.createElement("span");
        span.className = "material-symbols-outlined " + cssClass;
        span.textContent = iconName;
        return span;
    }

    // ===============================
    // 4. セレクタ種別判定 & 要素取得
    //    #ID 形式は getElementById で高速化
    // ===============================
    const ID_SELECTOR = /^#([\w-]+)$/;

    // roots未指定（または空配列＝pjax:complete/ready等の全体実行）ならdocument全体を、
    // roots指定時（dom_watcherのtickで新規追加された要素のみ）はそれらの配下＋要素自身に絞って探す。
    // 絞ることで、既存DOMに対する全体スキャンを避け無関係な変更時のコストを下げる（B-2 fan-out対策の一環）。
    function queryElements(selector, roots) {
        const m = selector.match(ID_SELECTOR);
        if (m) {
            const el = document.getElementById(m[1]);
            return el ? [el] : [];
        }
        if (!roots || !roots.length) {
            try {
                return Array.from(document.querySelectorAll(selector));
            } catch (e) {
                console.warn("[icon.js] 不正なセレクタのためスキップします", selector, e);
                return [];
            }
        }
        try {
            const found = [];
            for (const root of roots) {
                if (root.matches && root.matches(selector)) { found.push(root); }
                if (root.querySelectorAll) { found.push(...root.querySelectorAll(selector)); }
            }
            return found;
        } catch (e) {
            console.warn("[icon.js] 不正なセレクタのためスキップします", selector, e);
            return [];
        }
    }

    // ===============================
    // 5. アイコン適用（全マップを1ループ）
    // ===============================
    function applyIcons(defs, roots) {
        for (const { s, c, i } of defs) {
            const cssClass = CLASS_MAP[c];
            for (const el of queryElements(s, roots)) {
                if (applied.has(el)) continue;
                applied.add(el);
                el.insertBefore(createIconSpan(cssClass, i), el.firstChild);
            }
        }
    }

    // ===============================
    // 6. カスタムマップのマージ
    //    サイト側の定義（window.__pleasanterCustomIconMap）が
    //    このスクリプトより後に読み込まれる可能性があるため、
    //    実際にマージできるまで毎回チェックする（マージ後は再実行しない）
    // ===============================
    let merged = false;
    let allDefs = ICON_DEFS;

    function mergeCustomDefs() {
        if (merged) return;

        const custom = window.__pleasanterCustomIconMap;
        if (!custom || typeof custom !== "object") return;

        merged = true;

        const extra = [];
        for (const [color, map] of Object.entries(custom)) {
            if (!CLASS_MAP[color] || !map || typeof map !== "object") continue;
            for (const [selector, icon] of Object.entries(map)) {
                if (typeof selector !== "string" || typeof icon !== "string") continue;
                extra.push({ s: selector, c: color, i: icon });
            }
        }
        if (extra.length) allDefs = [...ICON_DEFS, ...extra];
    }

    // ===============================
    // 7. メイン実行
    // ===============================
    // changedRoots：dom_watcher.jsの共有Observerから渡される、直近で新規追加された要素の配列
    // （ready/pjax:complete からの直接呼び出し時は未指定＝document全体を対象にする）
    function runIconApply(changedRoots) {
        mergeCustomDefs();
        // $(document).ready(runIconApply)・$(document).on("pjax:complete", runIconApply)の
        // ようにイベントハンドラとして直接登録しているため、呼び出し元次第でjQueryEventや
        // jQuery関数自体（どちらも.lengthを持つがiterableではない）が渡ってくることがある。
        // 配列（dom_watcher.jsのpendingAdded）以外はroots未指定＝全体スキャン扱いにする
        applyIcons(allDefs, Array.isArray(changedRoots) ? changedRoots : undefined);
    }

    // ===============================
    // 8. イベント登録
    //    pjax:complete のみ（success との重複を排除）
    // ===============================
    $(document).on("pjax:complete", runIconApply);
    $(document).ready(runIconApply);

    // ===============================
    // 9. DOM監視（js/common/dom_watcher.js に集約。manifestでこのファイルより先に読まれる）
    // ===============================
    window.__pleasanterWatch(runIconApply, { delay: 25, guard: "icon" });

    });
})();

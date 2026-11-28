-- 极简菜单：看书时的菜单（KOReader v2026.07.1，Kindle Voyage）
-- 放到设备的 koreader/settings/reader_menu_order.lua；删掉此文件并重启 KOReader 即恢复默认。
-- 规则见同目录《说明.md》。改完请跑 check_menu_ids.py。
--
-- 注意（menusorter.lua 的行为）：
--   * 这里每个键会整块替换默认排列里的同名键；没写的键保留默认内容，
--     所以默认排列里的每个容器都在这里重写了一遍，避免两处抢同一项。
--   * 容器不能新建，只能用程序里本来就有的 id。
--   * 不用的标签页（typeset / tools / search）必须写成空表并放进 KOMenu:disabled，
--     否则会作为没有文字的孤儿项塞进第一个标签页。
--   * 同一个 id 不要出现两次。
return {
    ["KOMenu:menu_buttons"] = {
        "navi",         -- 图标 appbar.navigation
        "setting",      -- 图标 appbar.settings
        "filemanager",  -- 图标 appbar.filebrowser；没有内容，点图标直接回书架
        "main",         -- 图标 appbar.menu
    },

    -- 标签页 1：目录 / 书签 / 跳转 / 搜索
    navi = {
        "table_of_contents",
        "bookmarks",
        "----------------------------",
        "skim_to",
        "go_to",
        "----------------------------",
        "fulltext_search",
    },

    -- 标签页 2：字体 / 前光 / 夜间 / 状态栏
    setting = {
        "change_font",
        "----------------------------",
        "frontlight",
        "night_mode",
        "----------------------------",
        "status_bar",
    },

    -- 标签页 3：回书架（纯按钮，不能放东西）
    filemanager = {},

    -- 标签页 4：统计 / 导出 / 同步 / 退出，最下面是“更多工具”
    main = {
        "statistics",
        "exporter",
        "progress_sync",
        "----------------------------",
        "exit",
        "----------------------------",
        "more_tools",
    },

    -- 以下全部藏在 标签页 4 > 更多工具 里 ------------------------------

    more_tools = {
        "search_menu",
        "----------------------------",
        "navigation",
        "document",
        "screen",
        "taps_and_gestures",
        "network",
        "device",
        "language",
        "----------------------------",
        "plugin_management",
        "patch_management",
        "----------------------------",
        "dictionary_lookup",
        "dictionary_lookup_history",
        "vocabbuilder",
        "wikipedia_lookup",
        "wikipedia_history",
        "translate_current_page",
        "fulltext_search_findall_results",
        "bookmark_search",
        "find_book_in_calibre_catalog",
        "----------------------------",
        "dictionary_settings",
        "wikipedia_settings",
        "translation_settings",
        "fulltext_search_settings",
        "----------------------------",
        "history",
        "open_previous_document",
        "favorites",
        "collections",
        "bookmark_browser",
        "----------------------------",
        "profiles",
        "read_timer",
        "calibre",
        "cloudstorage",
        "move_to_archive",
        "wallabag",
        "news_downloader",
        "text_editor",
        "qrclipboard",
        "auto_frontlight",
        "battery_statistics",
        "book_shortcuts",
        "synchronize_time",
        "keep_alive",
        "doc_setting_tweak",
        "terminal",
        "----------------------------",
        "mass_storage_actions",
        "help",
        "exit_menu",
    },

    -- 更多工具 > 导航：先是看书时的次要导航功能，后面是原有的按键设置
    navigation = {
        "book_map",
        "page_browser",
        "----------------------------",
        "bookmark_browsing_mode",
        "toggle_bookmark",
        "go_to_previous_location",
        "go_to_next_location",
        "hide_nonlinear_flows",
        "autoturn",
        "----------------------------",
        "navi_settings",
        "----------------------------",
        "back_to_exit",
        "back_in_filemanager",
        "back_in_reader",
        "backspace_as_back",
        "----------------------------",
        "physical_buttons_setup",
        "----------------------------",
        "android_volume_keys",
        "android_haptic_feedback",
        "android_back_button",
        "----------------------------",
        "opening_page_location_stack",
        "skim_dialog_position",
    },

    -- 更多工具 > 导航 > 设置：目录和书签的设置（默认内容不变）
    navi_settings = {
        "toc_ticks_level_ignore",
        "----------------------------",
        "toc_items_per_page",
        "toc_items_font_size",
        "toc_items_show_chapter_length",
        "toc_items_with_dots",
        "----------------------------",
        "toc_alt_toc",
        "----------------------------",
        "handmade_toc",
        "handmade_hidden_flows",
        "handmade_settings",
        "----------------------------",
        "page_map",
        "bookmarks_settings",
    },

    -- 更多工具 > 文档：书籍信息、排版类功能，后面是原有的文档设置
    document = {
        "book_info",
        "book_status",
        "----------------------------",
        "document_settings",
        "set_render_style",
        "style_tweaks",
        "typography",
        "----------------------------",
        "switch_zoom_mode",
        "page_overlap",
        "speed_reading_module_perception_expander",
        "highlight_options",
        "selection_text",
        "panel_zoom_options",
        "djvu_render_mode",
        "start_content_selection",
        "----------------------------",
        "document_metadata_location",
        "document_auto_save",
        "document_metadata_arc",
        "document_end_action",
        "language_support",
        "----------------------------",
        "partial_rerendering",
    },

    -- 更多工具 > 屏幕（默认内容不变）
    screen = {
        "screensaver",
        "coverimage",
        "autodim",
        "----------------------------",
        "screen_rotation",
        "----------------------------",
        "screen_dpi",
        "screen_eink_opt",
        "autowarmth",
        "color_rendering",
        "----------------------------",
        "screen_timeout",
        "fullscreen",
        "----------------------------",
        "screen_notification",
    },

    -- 更多工具 > 点击与手势（默认内容不变）
    taps_and_gestures = {
        "gesture_manager",
        "gesture_overview",
        "gesture_intervals",
        "----------------------------",
        "ignore_hold_corners",
        "screen_disable_double_tap",
        "----------------------------",
        "follow_links",
        "----------------------------",
        "menu_activate",
        "page_turns",
        "scrolling",
        "long_press",
    },

    -- 更多工具 > 网络（默认内容不变；SSH 服务器在最后）
    network = {
        "network_wifi",
        "network_proxy",
        "network_powersave",
        "network_restore",
        "network_info",
        "network_before_wifi_action",
        "network_after_wifi_action",
        "network_dismiss_scan",
        "----------------------------",
        "ssh",
    },

    -- 更多工具 > 设备（默认内容不变）
    device = {
        "keyboard_layout",
        "external_keyboard",
        "font_ui_fallbacks",
        "----------------------------",
        "time",
        "units",
        "device_status_alarm",
        "charging_led",
        "autostandby",
        "autosuspend",
        "autoshutdown",
        "pageturn_power",
        "ignore_sleepcover",
        "ignore_open_sleepcover",
        "cover_events",
        "ignore_battery_optimizations",
        "mass_storage_settings",
        "file_ext_assoc",
        "screenshot",
    },

    -- 更多工具 > 帮助：“菜单搜索”提到了更多工具的第一项；“更新”从主菜单挪到这里
    help = {
        "quickstart_guide",
        "----------------------------",
        "report_bug",
        "plugins_disable_external",
        "----------------------------",
        "ota_update",
        "system_statistics",
        "version",
        "about",
    },

    -- 更多工具 > 退出（子菜单）：重启 KOReader、休眠等；直接退出在标签页 4
    exit_menu = {
        "restart_koreader",
        "----------------------------",
        "sleep",
        "poweroff",
        "reboot",
        "start_bq",
    },

    -- 不用的容器：清空，并在下面禁用 ----------------------------------
    typeset = {},
    tools = {},
    search = {},
    search_settings = {},

    ["KOMenu:disabled"] = {
        "typeset",          -- 标签页，内容已搬进 更多工具 > 文档
        "tools",            -- 标签页，内容已搬进 标签页 4 和 更多工具
        "search",           -- 标签页，内容已搬进 标签页 1 和 更多工具
        "search_settings",  -- 只是一个叫“设置”的空壳，里面四项已直接列在更多工具里
    },
}

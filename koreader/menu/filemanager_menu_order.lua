-- 极简菜单：书架页的菜单（KOReader v2026.07.1，Kindle Voyage，封面墙插件 Project: Title）
-- 放到设备的 koreader/settings/filemanager_menu_order.lua；删掉此文件并重启 KOReader 即恢复默认。
-- 规则见同目录《说明.md》。改完请跑 check_menu_ids.py。
--
-- 注意（menusorter.lua 的行为）：
--   * 这里每个键会整块替换默认排列里的同名键；没写的键保留默认内容，
--     所以默认排列里的每个容器都在这里重写了一遍，避免两处抢同一项。
--   * 容器不能新建，只能用程序里本来就有的 id。
--   * 不用的标签页（tools / search）必须写成空表并放进 KOMenu:disabled，
--     否则会作为没有文字的孤儿项塞进第一个标签页。
--   * 同一个 id 不要出现两次。
return {
    ["KOMenu:menu_buttons"] = {
        "filemanager_settings",  -- 图标 appbar.filebrowser
        "setting",               -- 图标 appbar.settings
        "main",                  -- 图标 appbar.menu
    },

    -- 标签页 1：显示模式（封面墙设置）/ 排序 / 搜索书
    filemanager_settings = {
        "filemanager_display_mode",
        "----------------------------",
        "sort_by",
        "reverse_sorting",
        "----------------------------",
        "file_search",
    },

    -- 标签页 2：前光 / 夜间
    setting = {
        "frontlight",
        "night_mode",
    },

    -- 标签页 3：OPDS / 统计 / 同步 / 退出，最下面是“更多工具”
    main = {
        "opds",
        "statistics",
        "progress_sync",
        "----------------------------",
        "exit",
        "----------------------------",
        "more_tools",
    },

    -- 以下全部藏在 标签页 3 > 更多工具 里 ------------------------------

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
        "advanced_settings",
        "developer_options",
        "----------------------------",
        "filebrowser_settings",
        "show_filter",
        "sort_mixed",
        "----------------------------",
        "history",
        "open_last_document",
        "favorites",
        "collections",
        "bookmark_browser",
        "file_search_results",
        "----------------------------",
        "dictionary_lookup",
        "dictionary_lookup_history",
        "vocabbuilder",
        "wikipedia_lookup",
        "wikipedia_history",
        "find_book_in_calibre_catalog",
        "dictionary_settings",
        "wikipedia_settings",
        "----------------------------",
        "exporter",
        "profiles",
        "cloud_storage",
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

    -- 更多工具 > 导航：第一项是“启动时打开什么”（原在书架标签页），其余默认内容不变
    navigation = {
        "start_with",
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

    -- 更多工具 > 文档（默认内容不变）
    document = {
        "document_metadata_location",
        "document_metadata_location_move",
        "document_auto_save",
        "document_metadata_arc",
        "document_end_action",
        "language_support",
    },

    -- 更多工具 > 屏幕（默认内容不变）
    screen = {
        "screensaver",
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
        "menu_activate",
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

    -- 更多工具 > 退出（子菜单）：重启 KOReader、休眠等；直接退出在标签页 3
    exit_menu = {
        "restart_koreader",
        "----------------------------",
        "sleep",
        "poweroff",
        "reboot",
        "start_bq",
    },

    -- 不用的容器：清空，并在下面禁用 ----------------------------------
    tools = {},
    search = {},
    search_settings = {},
    plus_menu = {},

    ["KOMenu:disabled"] = {
        "tools",            -- 标签页，内容已搬进 标签页 3 和 更多工具
        "search",           -- 标签页，内容已搬进 标签页 1 / 3 和 更多工具
        "search_settings",  -- 只是一个叫“设置”的空壳，里面两项已直接列在更多工具里
        "plus_menu",        -- 只有非触屏设备才有的“+”标签页，Voyage 上本来就不存在
    },
}

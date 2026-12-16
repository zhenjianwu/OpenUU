//! Main GTK4 / Libadwaita desktop window for OpenUU Linux (Remote Home, Device Book,
//! 5-Layer Link Diagnostics, X11/Wayland Permissions & GNOME Extension Installer, Settings & Updates).

use std::cell::RefCell;
use std::rc::Rc;
use std::sync::Arc;
use std::time::Duration;

use gtk4::gdk;
use gtk4::glib;
use gtk4::prelude::*;

use crate::bridge::CoreBridge;
use crate::client::device_book::DeviceBookStore;
use crate::client::proxy_window::SessionWindowController;
use crate::client::session::RemotePeerSession;
use crate::host::platform::{
    detect_host_environment, install_and_enable_gnome_extension, HostBackendKind,
};
use crate::i18n::{set_language, tr, AppLanguage};
use crate::models::{
    app_config_dir, DeviceProbeQuery, DeviceProbeResult, KeyboardInputMode, LinuxPrefs,
    WanConfigModel,
};
use crate::ui::tray::{spawn_system_tray, TrayCommand};

/// Trait allowing `MainWindow` to control the local Host coordinator cleanly.
pub trait HostUiController: Send + Sync {
    fn active_pin(&self) -> String;
    fn active_port(&self) -> u16;
    fn is_running(&self) -> bool;
    fn set_enabled(&self, enabled: bool) -> Result<(), String>;
    fn regenerate_pin(&self, strong: bool) -> String;
    fn set_stream_tuning(&self, target_fps: u32, dynamic_res: bool);
}

pub struct MainWindow {
    app: gtk4::Application,
    win: gtk4::ApplicationWindow,
    core: Arc<CoreBridge>,
    host_ctrl: Arc<dyn HostUiController>,
    device_book: Arc<DeviceBookStore>,
    prefs: Rc<RefCell<LinuxPrefs>>,
    code_label: gtk4::Label,
    pin_label: gtk4::Label,
    host_status_label: gtk4::Label,
    lan_list_box: gtk4::ListBox,
    book_list_box: gtk4::ListBox,
    trusted_list_box: gtk4::ListBox,
    perm_summary_label: gtk4::Label,
    active_sessions: RefCell<Vec<Rc<SessionWindowController>>>,
}

impl MainWindow {
    pub fn build(
        app: &gtk4::Application,
        core: Arc<CoreBridge>,
        host_ctrl: Arc<dyn HostUiController>,
        prefs: LinuxPrefs,
    ) -> Rc<Self> {
        let _ = core.start_discovery();
        let snap = core.identity_snapshot();

        let win = gtk4::ApplicationWindow::builder()
            .application(app)
            .title("OpenUU")
            .default_width(940)
            .default_height(640)
            .build();

        let header = gtk4::HeaderBar::new();
        let ver_badge = gtk4::Label::new(Some(&format!("v{}", CoreBridge::core_version())));
        ver_badge.add_css_class("dim-label");
        header.pack_end(&ver_badge);
        win.set_titlebar(Some(&header));

        let split = gtk4::Box::new(gtk4::Orientation::Horizontal, 0);
        let stack = gtk4::Stack::new();
        stack.set_transition_type(gtk4::StackTransitionType::Crossfade);
        stack.set_hexpand(true);
        stack.set_vexpand(true);

        let sidebar = gtk4::StackSidebar::new();
        sidebar.set_stack(&stack);
        sidebar.set_size_request(200, -1);

        split.append(&sidebar);
        split.append(&gtk4::Separator::new(gtk4::Orientation::Vertical));
        split.append(&stack);
        win.set_child(Some(&split));

        let code_label = gtk4::Label::new(Some(&if snap.formatted_code.is_empty() {
            "--- --- ---".to_string()
        } else {
            snap.formatted_code.clone()
        }));
        code_label.add_css_class("title-1");
        code_label.set_selectable(true);

        let pin_label = gtk4::Label::new(Some(&host_ctrl.active_pin()));
        pin_label.add_css_class("title-2");
        pin_label.set_selectable(true);

        let host_status_label = gtk4::Label::new(None);
        host_status_label.set_xalign(0.0);
        host_status_label.add_css_class("dim-label");

        let lan_list_box = gtk4::ListBox::new();
        lan_list_box.set_selection_mode(gtk4::SelectionMode::None);
        lan_list_box.add_css_class("boxed-list");

        let book_list_box = gtk4::ListBox::new();
        book_list_box.set_selection_mode(gtk4::SelectionMode::None);
        book_list_box.add_css_class("boxed-list");

        let trusted_list_box = gtk4::ListBox::new();
        trusted_list_box.set_selection_mode(gtk4::SelectionMode::None);
        trusted_list_box.add_css_class("boxed-list");

        let perm_summary_label = gtk4::Label::new(None);
        perm_summary_label.set_xalign(0.0);
        perm_summary_label.set_wrap(true);

        let mw = Rc::new(Self {
            app: app.clone(),
            win: win.clone(),
            core: core.clone(),
            host_ctrl,
            device_book: Arc::new(DeviceBookStore::load()),
            prefs: Rc::new(RefCell::new(prefs)),
            code_label,
            pin_label,
            host_status_label,
            lan_list_box,
            book_list_box,
            trusted_list_box,
            perm_summary_label,
            active_sessions: RefCell::new(Vec::new()),
        });

        stack.add_titled(
            &mw.build_remote_home_page(),
            Some("remote"),
            tr("远程控制", "Remote Control"),
        );
        stack.add_titled(
            &mw.build_device_book_page(),
            Some("devices"),
            tr("设备列表", "Devices"),
        );
        stack.add_titled(
            &mw.build_diagnostics_page(),
            Some("diag"),
            tr("链路诊断", "Link Diagnostics"),
        );
        stack.add_titled(
            &mw.build_permissions_page(),
            Some("security"),
            tr("安全与权限", "Permissions"),
        );
        stack.add_titled(
            &mw.build_settings_page(),
            Some("settings"),
            tr("设置与更新", "Settings"),
        );

        mw.refresh_identity_and_status();
        mw.refresh_lan_peers();
        mw.refresh_device_book(None);
        mw.refresh_permissions_and_trusted();

        // Background refresh timer for identity (9-digit WAN code), LAN mDNS peers & permission state
        {
            let m = mw.clone();
            glib::timeout_add_local(Duration::from_millis(2500), move || {
                m.refresh_identity_and_status();
                m.refresh_lan_peers();
                glib::ControlFlow::Continue
            });
        }

        // Spawn Freedesktop D-Bus system tray
        let (tray_tx, tray_rx) = async_channel::bounded::<TrayCommand>(16);
        let _tray = spawn_system_tray(snap.formatted_code, tray_tx);
        {
            let m = mw.clone();
            glib::MainContext::default().spawn_local(async move {
                while let Ok(cmd) = tray_rx.recv().await {
                    match cmd {
                        TrayCommand::ShowMainWindow => m.win.present(),
                        TrayCommand::CopyDeviceCode => m.copy_to_clipboard(&m.code_label.text()),
                        TrayCommand::RefreshPin => {
                            let strong = m.prefs.borrow().strong_pin;
                            let new_pin = m.host_ctrl.regenerate_pin(strong);
                            m.pin_label.set_text(&new_pin);
                            m.prefs.borrow_mut().host_pin = new_pin;
                            m.prefs.borrow().save();
                        }
                        TrayCommand::Quit => m.app.quit(),
                    }
                }
            });
        }

        win.present();
        mw
    }

    fn build_remote_home_page(self: &Rc<Self>) -> gtk4::ScrolledWindow {
        let scroller = gtk4::ScrolledWindow::builder()
            .hscrollbar_policy(gtk4::PolicyType::Never)
            .build();
        let page = gtk4::Box::new(gtk4::Orientation::Vertical, 18);
        page.set_margin_top(20);
        page.set_margin_bottom(20);
        page.set_margin_start(24);
        page.set_margin_end(24);

        // 1. Local Identity & Host Sharing Card
        let host_frame = gtk4::Frame::new(Some(tr("允许远程控制本机", "Allow Remote Control of This Linux PC")));
        let host_box = gtk4::Box::new(gtk4::Orientation::Vertical, 12);
        host_box.set_margin_top(14);
        host_box.set_margin_bottom(14);
        host_box.set_margin_start(16);
        host_box.set_margin_end(16);

        let top_row = gtk4::Box::new(gtk4::Orientation::Horizontal, 24);
        let code_col = gtk4::Box::new(gtk4::Orientation::Vertical, 4);
        code_col.set_hexpand(true);
        let code_cap = gtk4::Label::new(Some(tr("本机设备代码", "This Device Code")));
        code_cap.set_xalign(0.0);
        code_cap.add_css_class("dim-label");
        self.code_label.set_xalign(0.0);
        code_col.append(&code_cap);
        code_col.append(&self.code_label);

        let pin_col = gtk4::Box::new(gtk4::Orientation::Vertical, 4);
        let pin_cap = gtk4::Label::new(Some(tr("访问验证码 (PIN)", "Access PIN")));
        pin_cap.set_xalign(0.0);
        pin_cap.add_css_class("dim-label");
        self.pin_label.set_xalign(0.0);
        pin_col.append(&pin_cap);
        pin_col.append(&self.pin_label);

        top_row.append(&code_col);
        top_row.append(&pin_col);

        let btn_row = gtk4::Box::new(gtk4::Orientation::Horizontal, 8);
        let copy_code_btn = gtk4::Button::with_label(tr("复制设备码", "Copy Code"));
        let copy_ticket_btn = gtk4::Button::with_label(tr("复制免配置连接票据", "Copy openuu:// Ticket"));
        let regen_pin_btn = gtk4::Button::with_label(tr("刷新验证码", "Refresh PIN"));

        let host_switch = gtk4::Switch::new();
        host_switch.set_active(self.host_ctrl.is_running());
        host_switch.set_valign(gtk4::Align::Center);
        let switch_lbl = gtk4::Label::new(Some(tr("启用受控服务", "Host Service")));

        let spacer = gtk4::Box::new(gtk4::Orientation::Horizontal, 0);
        spacer.set_hexpand(true);

        btn_row.append(&copy_code_btn);
        btn_row.append(&copy_ticket_btn);
        btn_row.append(&regen_pin_btn);
        btn_row.append(&spacer);
        btn_row.append(&switch_lbl);
        btn_row.append(&host_switch);

        {
            let m = self.clone();
            copy_code_btn.connect_clicked(move |_| {
                let snap = m.core.identity_snapshot();
                let txt = if !snap.formatted_code.is_empty() {
                    snap.formatted_code
                } else {
                    m.code_label.text().to_string()
                };
                m.copy_to_clipboard(&txt);
            });
        }
        {
            let m = self.clone();
            copy_ticket_btn.connect_clicked(move |_| {
                let snap = m.core.identity_snapshot();
                if !snap.host_ticket.is_empty() {
                    m.copy_to_clipboard(&snap.host_ticket);
                }
            });
        }
        {
            let m = self.clone();
            regen_pin_btn.connect_clicked(move |_| {
                let strong = m.prefs.borrow().strong_pin;
                let pin = m.host_ctrl.regenerate_pin(strong);
                m.pin_label.set_text(&pin);
                m.prefs.borrow_mut().host_pin = pin;
                m.prefs.borrow().save();
            });
        }
        {
            let m = self.clone();
            host_switch.connect_state_set(move |_, active| {
                let _ = m.host_ctrl.set_enabled(active);
                m.prefs.borrow_mut().host_enabled = active;
                m.prefs.borrow().save();
                m.pin_label.set_text(&m.host_ctrl.active_pin());
                m.refresh_identity_and_status();
                glib::Propagation::Proceed
            });
        }

        host_box.append(&top_row);
        host_box.append(&btn_row);
        host_box.append(&self.host_status_label);
        host_frame.set_child(Some(&host_box));

        // 2. Connect to Remote Device Card
        let conn_frame = gtk4::Frame::new(Some(tr("远程控制其他设备", "Control a Remote Device")));
        let conn_box = gtk4::Box::new(gtk4::Orientation::Vertical, 10);
        conn_box.set_margin_top(14);
        conn_box.set_margin_bottom(14);
        conn_box.set_margin_start(16);
        conn_box.set_margin_end(16);

        let form_row = gtk4::Box::new(gtk4::Orientation::Horizontal, 8);
        let target_entry = gtk4::Entry::new();
        target_entry.set_hexpand(true);
        target_entry.set_placeholder_text(Some(tr(
            "输入对方 9 位设备代码、局域网 IP 或 openuu:// 票据",
            "Enter 9-digit Device Code, LAN IP, or openuu:// ticket",
        )));

        let remote_pin_entry = gtk4::PasswordEntry::new();
        remote_pin_entry.set_show_peek_icon(true);
        remote_pin_entry.set_placeholder_text(Some(tr("验证码 (已信任可留空)", "Access PIN")));

        let connect_btn = gtk4::Button::with_label(tr("立即连接", "Connect"));
        connect_btn.add_css_class("suggested-action");

        form_row.append(&target_entry);
        form_row.append(&remote_pin_entry);
        form_row.append(&connect_btn);

        {
            let m = self.clone();
            let te = target_entry.clone();
            let pe = remote_pin_entry.clone();
            connect_btn.connect_clicked(move |_| {
                let target = te.text().trim().to_string();
                let pin = pe.text().trim().to_string();
                if !target.is_empty() {
                    m.launch_client_session(&target, &pin, "");
                }
            });
        }

        conn_box.append(&form_row);
        conn_frame.set_child(Some(&conn_box));

        // 3. LAN Auto-Discovery Section
        let lan_hdr = gtk4::Label::new(Some(tr(
            "局域网内发现的 OpenUU 设备",
            "Discovered OpenUU Devices on LAN",
        )));
        lan_hdr.set_xalign(0.0);
        lan_hdr.add_css_class("heading");

        page.append(&host_frame);
        page.append(&conn_frame);
        page.append(&lan_hdr);
        page.append(&self.lan_list_box);

        scroller.set_child(Some(&page));
        scroller
    }

    fn build_device_book_page(self: &Rc<Self>) -> gtk4::ScrolledWindow {
        let scroller = gtk4::ScrolledWindow::builder()
            .hscrollbar_policy(gtk4::PolicyType::Never)
            .build();
        let page = gtk4::Box::new(gtk4::Orientation::Vertical, 12);
        page.set_margin_top(20);
        page.set_margin_bottom(20);
        page.set_margin_start(24);
        page.set_margin_end(24);

        let top_bar = gtk4::Box::new(gtk4::Orientation::Horizontal, 8);
        let title = gtk4::Label::new(Some(tr("已保存的远程设备", "Saved Remote Devices")));
        title.set_xalign(0.0);
        title.set_hexpand(true);
        title.add_css_class("title-3");

        let probe_btn = gtk4::Button::with_label(tr("探测在线状态", "Check Online Status"));
        {
            let m = self.clone();
            probe_btn.connect_clicked(move |btn| {
                btn.set_sensitive(false);
                let queries: Vec<DeviceProbeQuery> = m
                    .device_book
                    .list()
                    .into_iter()
                    .map(|d| DeviceProbeQuery {
                        id: d.id,
                        target: d.target,
                        pin: d.pin,
                        endpoint_id: d.endpoint_id,
                    })
                    .collect();
                let core = m.core.clone();
                let m_inner = m.clone();
                let btn_weak = btn.downgrade();
                glib::MainContext::default().spawn_local(async move {
                    let json = core.probe_devices_online(&queries).await;
                    let parsed: Vec<DeviceProbeResult> =
                        serde_json::from_str(&json).unwrap_or_default();
                    m_inner.refresh_device_book(Some(&parsed));
                    if let Some(b) = btn_weak.upgrade() {
                        b.set_sensitive(true);
                    }
                });
            });
        }

        top_bar.append(&title);
        top_bar.append(&probe_btn);
        page.append(&top_bar);
        page.append(&self.book_list_box);

        scroller.set_child(Some(&page));
        scroller
    }

    fn build_diagnostics_page(self: &Rc<Self>) -> gtk4::Box {
        let page = gtk4::Box::new(gtk4::Orientation::Vertical, 12);
        page.set_margin_top(20);
        page.set_margin_bottom(20);
        page.set_margin_start(24);
        page.set_margin_end(24);

        let desc = gtk4::Label::new(Some(tr(
            "5 层无损链路健康诊断（不抢占对方正在进行的远控会话）：测试局域网直连、IPv6/STUN P2P、中继延迟及音视频下行吞吐。",
            "Non-disruptive 5-layer Link Health Diagnostics (LAN, IPv6/STUN P2P, Relay RTT, and downlink bandwidth).",
        )));
        desc.set_xalign(0.0);
        desc.set_wrap(true);
        desc.add_css_class("dim-label");

        let row = gtk4::Box::new(gtk4::Orientation::Horizontal, 8);
        let target_entry = gtk4::Entry::new();
        target_entry.set_hexpand(true);
        target_entry.set_placeholder_text(Some(tr("目标设备码 / IP / 票据", "Target Device Code / IP / Ticket")));
        let pin_entry = gtk4::PasswordEntry::new();
        pin_entry.set_show_peek_icon(true);
        pin_entry.set_placeholder_text(Some("PIN"));
        let run_btn = gtk4::Button::with_label(tr("开始诊断", "Run Diagnostics"));
        run_btn.add_css_class("suggested-action");

        row.append(&target_entry);
        row.append(&pin_entry);
        row.append(&run_btn);

        let text_view = gtk4::TextView::new();
        text_view.set_editable(false);
        text_view.set_monospace(true);
        text_view.set_top_margin(10);
        text_view.set_bottom_margin(10);
        text_view.set_left_margin(10);
        text_view.set_right_margin(10);

        let scroller = gtk4::ScrolledWindow::builder()
            .vexpand(true)
            .child(&text_view)
            .build();

        {
            let core = self.core.clone();
            let port = self.prefs.borrow().host_port;
            let buf = text_view.buffer();
            run_btn.connect_clicked(move |btn| {
                let target = target_entry.text().trim().to_string();
                if target.is_empty() {
                    return;
                }
                let pin = pin_entry.text().trim().to_string();
                buf.set_text("");
                btn.set_sensitive(false);
                let rx = core.diagnose_target_stream(&target, port, &pin);
                let buf_clone = buf.clone();
                let btn_weak = btn.downgrade();
                glib::MainContext::default().spawn_local(async move {
                    while let Ok(line) = rx.recv().await {
                        let mut end = buf_clone.end_iter();
                        if let Some(step) = line.strip_prefix("PROGRESS:") {
                            buf_clone.insert(&mut end, &format!("• {step}\n"));
                        } else if let Some(res_json) = line.strip_prefix("RESULT:") {
                            let pretty = serde_json::from_str::<serde_json::Value>(res_json)
                                .ok()
                                .and_then(|v| serde_json::to_string_pretty(&v).ok())
                                .unwrap_or_else(|| res_json.to_string());
                            buf_clone.insert(&mut end, &format!("\n=== REPORT ===\n{pretty}\n"));
                            break;
                        }
                    }
                    if let Some(b) = btn_weak.upgrade() {
                        b.set_sensitive(true);
                    }
                });
            });
        }

        page.append(&desc);
        page.append(&row);
        page.append(&scroller);
        page
    }

    fn build_permissions_page(self: &Rc<Self>) -> gtk4::ScrolledWindow {
        let scroller = gtk4::ScrolledWindow::builder()
            .hscrollbar_policy(gtk4::PolicyType::Never)
            .build();
        let page = gtk4::Box::new(gtk4::Orientation::Vertical, 16);
        page.set_margin_top(20);
        page.set_margin_bottom(20);
        page.set_margin_start(24);
        page.set_margin_end(24);

        let env_frame = gtk4::Frame::new(Some(tr(
            "Linux 桌面合成器与单窗远控能力状态",
            "Linux Display Server & Single-Window Capability",
        )));
        let env_box = gtk4::Box::new(gtk4::Orientation::Vertical, 10);
        env_box.set_margin_top(12);
        env_box.set_margin_bottom(12);
        env_box.set_margin_start(16);
        env_box.set_margin_end(16);

        let action_row = gtk4::Box::new(gtk4::Orientation::Horizontal, 8);
        let install_ext_btn = gtk4::Button::with_label(tr(
            "一键安装 / 启用 GNOME Wayland 单窗增强扩展",
            "Install & Enable GNOME Wayland Single-Window Extension",
        ));
        install_ext_btn.add_css_class("suggested-action");
        let recheck_btn = gtk4::Button::with_label(tr("重新检测", "Re-check"));

        let ext_feedback = gtk4::Label::new(None);
        ext_feedback.set_xalign(0.0);
        ext_feedback.add_css_class("dim-label");

        {
            let m = self.clone();
            let fb = ext_feedback.clone();
            install_ext_btn.connect_clicked(move |_| match install_and_enable_gnome_extension() {
                Ok(status) => {
                    if status == "enabled_live" {
                        fb.set_text(tr(
                            "GNOME 单窗扩展已成功启用！现在可直接远程控制单个应用窗口。",
                            "GNOME Single-Window Extension is active! Single-App Window Mode unlocked.",
                        ));
                    } else {
                        fb.set_text(tr(
                            "扩展文件已写入 ~/.local/share/gnome-shell/extensions/，请注销并重新登录 GNOME 会话以激活（激活前仍可使用标准 Portal 整屏远控）。",
                            "Extension installed. Please log out and log back into GNOME Wayland to activate (Portal Full-Screen works immediately).",
                        ));
                    }
                    m.refresh_permissions_and_trusted();
                }
                Err(err) => {
                    fb.set_text(&format!("Error: {err}"));
                }
            });
        }
        {
            let m = self.clone();
            recheck_btn.connect_clicked(move |_| {
                m.refresh_permissions_and_trusted();
            });
        }

        action_row.append(&install_ext_btn);
        action_row.append(&recheck_btn);

        env_box.append(&self.perm_summary_label);
        env_box.append(&action_row);
        env_box.append(&ext_feedback);
        env_frame.set_child(Some(&env_box));

        let trusted_hdr = gtk4::Label::new(Some(tr(
            "已信任控制端设备（允许免验证码重连本机）",
            "Trusted Controllers (Passwordless Reconnect)",
        )));
        trusted_hdr.set_xalign(0.0);
        trusted_hdr.add_css_class("heading");

        page.append(&env_frame);
        page.append(&trusted_hdr);
        page.append(&self.trusted_list_box);

        scroller.set_child(Some(&page));
        scroller
    }

    fn build_settings_page(self: &Rc<Self>) -> gtk4::ScrolledWindow {
        let scroller = gtk4::ScrolledWindow::builder()
            .hscrollbar_policy(gtk4::PolicyType::Never)
            .build();
        let page = gtk4::Box::new(gtk4::Orientation::Vertical, 16);
        page.set_margin_top(20);
        page.set_margin_bottom(20);
        page.set_margin_start(24);
        page.set_margin_end(24);

        // General Preferences
        let pref_frame = gtk4::Frame::new(Some(tr("通用与画面偏好", "General & Stream Preferences")));
        let pref_grid = gtk4::Grid::builder()
            .row_spacing(10)
            .column_spacing(16)
            .margin_top(12)
            .margin_bottom(12)
            .margin_start(16)
            .margin_end(16)
            .build();

        let lang_dd = gtk4::DropDown::from_strings(&["Auto", "简体中文", "English"]);
        let cur_lang_idx = match self.prefs.borrow().language {
            AppLanguage::Auto => 0,
            AppLanguage::ZhCn => 1,
            AppLanguage::En => 2,
        };
        lang_dd.set_selected(cur_lang_idx);
        {
            let prefs = self.prefs.clone();
            lang_dd.connect_selected_notify(move |dd| {
                let lang = match dd.selected() {
                    1 => AppLanguage::ZhCn,
                    2 => AppLanguage::En,
                    _ => AppLanguage::Auto,
                };
                set_language(lang);
                prefs.borrow_mut().language = lang;
                prefs.borrow().save();
            });
        }

        let fps_dd = gtk4::DropDown::from_strings(&["30 FPS", "45 FPS", "60 FPS"]);
        let fps_idx = match self.prefs.borrow().target_fps {
            30 => 0,
            60 => 2,
            _ => 1,
        };
        fps_dd.set_selected(fps_idx);

        let dyn_res_chk = gtk4::CheckButton::with_label(tr(
            "弱网自动动态分辨率调节",
            "Adaptive Dynamic Resolution on WAN/Relay",
        ));
        dyn_res_chk.set_active(self.prefs.borrow().dynamic_resolution);

        let mac_cmd_chk = gtk4::CheckButton::with_label(tr(
            "远控 macOS 时将 Linux Ctrl 映射为 ⌘ Command",
            "Map Linux Ctrl to ⌘ Command when controlling macOS",
        ));
        mac_cmd_chk.set_active(self.prefs.borrow().map_ctrl_to_mac_cmd);

        let clip_chk = gtk4::CheckButton::with_label(tr(
            "启用双向剪贴板同步（文本与截图）",
            "Bidirectional Clipboard Sync (Text & Images)",
        ));
        clip_chk.set_active(self.prefs.borrow().clipboard_sync);

        {
            let prefs = self.prefs.clone();
            let hc = self.host_ctrl.clone();
            let dr = dyn_res_chk.clone();
            fps_dd.connect_selected_notify(move |dd| {
                let fps = match dd.selected() {
                    0 => 30,
                    2 => 60,
                    _ => 45,
                };
                prefs.borrow_mut().target_fps = fps;
                prefs.borrow().save();
                hc.set_stream_tuning(fps, dr.is_active());
            });
        }
        {
            let prefs = self.prefs.clone();
            let hc = self.host_ctrl.clone();
            dyn_res_chk.connect_toggled(move |chk| {
                let active = chk.is_active();
                let fps = prefs.borrow().target_fps;
                prefs.borrow_mut().dynamic_resolution = active;
                prefs.borrow().save();
                hc.set_stream_tuning(fps, active);
            });
        }
        {
            let prefs = self.prefs.clone();
            mac_cmd_chk.connect_toggled(move |chk| {
                prefs.borrow_mut().map_ctrl_to_mac_cmd = chk.is_active();
                prefs.borrow().save();
            });
        }
        {
            let prefs = self.prefs.clone();
            clip_chk.connect_toggled(move |chk| {
                prefs.borrow_mut().clipboard_sync = chk.is_active();
                prefs.borrow().save();
            });
        }

        let kb_mode_dd = gtk4::DropDown::from_strings(&[
            tr(
                "智能本地输入法 (推荐，支持中英文与死键)",
                "Smart Local IME (Recommended, ASCII, CJK & Dead Keys)",
            ),
            tr(
                "纯物理按键直通 (适配远端输入法 / 游戏长按)",
                "Raw Physical Keys (Remote OS IME / Gaming Key-Hold)",
            ),
        ]);
        kb_mode_dd.set_selected(match self.prefs.borrow().keyboard_mode {
            KeyboardInputMode::SmartIme => 0,
            KeyboardInputMode::RawHardware => 1,
        });
        {
            let prefs = self.prefs.clone();
            kb_mode_dd.connect_selected_notify(move |dd| {
                let mode = if dd.selected() == 1 {
                    KeyboardInputMode::RawHardware
                } else {
                    KeyboardInputMode::SmartIme
                };
                prefs.borrow_mut().keyboard_mode = mode;
                prefs.borrow().save();
            });
        }

        pref_grid.attach(&gtk4::Label::new(Some(tr("界面语言 (重启生效):", "Language:"))), 0, 0, 1, 1);
        pref_grid.attach(&lang_dd, 1, 0, 1, 1);
        pref_grid.attach(&gtk4::Label::new(Some(tr("受控端目标帧率:", "Host Target FPS:"))), 0, 1, 1, 1);
        pref_grid.attach(&fps_dd, 1, 1, 1, 1);
        pref_grid.attach(&gtk4::Label::new(Some(tr("远控键盘模式:", "Keyboard Input:"))), 0, 2, 1, 1);
        pref_grid.attach(&kb_mode_dd, 1, 2, 1, 1);
        pref_grid.attach(&dyn_res_chk, 0, 3, 2, 1);
        pref_grid.attach(&mac_cmd_chk, 0, 4, 2, 1);
        pref_grid.attach(&clip_chk, 0, 5, 2, 1);
        pref_frame.set_child(Some(&pref_grid));

        // WAN Server Configuration
        let wan_snap = self.core.identity_snapshot().wan_config;
        let wan_frame = gtk4::Frame::new(Some(tr("异地组网与自建中继服务", "WAN Coordination & Relay")));
        let wan_box = gtk4::Box::new(gtk4::Orientation::Vertical, 8);
        wan_box.set_margin_top(12);
        wan_box.set_margin_bottom(12);
        wan_box.set_margin_start(16);
        wan_box.set_margin_end(16);

        let coord_entry = gtk4::Entry::new();
        coord_entry.set_text(&wan_snap.coord_url);
        coord_entry.set_placeholder_text(Some("Coordination URL (https://openuu.1kb.ren)"));

        let relay_entry = gtk4::Entry::new();
        relay_entry.set_text(&wan_snap.relay_url);
        relay_entry.set_placeholder_text(Some("Relay URL (https://openuu-relay.1kb.ren)"));

        let save_wan_btn = gtk4::Button::with_label(tr("保存网络配置", "Save WAN Config"));
        let wan_status = gtk4::Label::new(None);
        wan_status.set_xalign(0.0);
        wan_status.add_css_class("dim-label");

        {
            let core = self.core.clone();
            let ce = coord_entry.clone();
            let re = relay_entry.clone();
            let ws = wan_status.clone();
            let tok = wan_snap.relay_auth_token.clone();
            save_wan_btn.connect_clicked(move |_| {
                let model = WanConfigModel {
                    coord_url: ce.text().trim().to_string(),
                    relay_url: re.text().trim().to_string(),
                    relay_auth_token: tok.clone(),
                    allow_insecure_tls: false,
                };
                match core.set_wan_config(&model) {
                    Ok(()) => ws.set_text(tr("网络配置已保存并生效。", "WAN config saved.")),
                    Err(e) => ws.set_text(&e),
                }
            });
        }

        wan_box.append(&coord_entry);
        wan_box.append(&relay_entry);
        wan_box.append(&save_wan_btn);
        wan_box.append(&wan_status);
        wan_frame.set_child(Some(&wan_box));

        // Software Update Check
        let upd_frame = gtk4::Frame::new(Some(tr("版本更新", "Software Update")));
        let upd_box = gtk4::Box::new(gtk4::Orientation::Horizontal, 10);
        upd_box.set_margin_top(12);
        upd_box.set_margin_bottom(12);
        upd_box.set_margin_start(16);
        upd_box.set_margin_end(16);

        let chan_dd = gtk4::DropDown::from_strings(&["Stable", "Beta"]);
        if self.prefs.borrow().update_channel == "beta" {
            chan_dd.set_selected(1);
        }
        let check_upd_btn = gtk4::Button::with_label(tr("检查更新", "Check for Updates"));
        let upd_lbl = gtk4::Label::new(Some(&format!(
            "{}: v{}",
            tr("当前版本", "Current"),
            CoreBridge::core_version()
        )));
        upd_lbl.set_hexpand(true);
        upd_lbl.set_xalign(0.0);
        upd_lbl.set_selectable(true);

        {
            let core = self.core.clone();
            let ul = upd_lbl.clone();
            let prefs = self.prefs.clone();
            let cd = chan_dd.clone();
            check_upd_btn.connect_clicked(move |btn| {
                let channel = if cd.selected() == 1 {
                    "beta"
                } else {
                    "stable"
                };
                prefs.borrow_mut().update_channel = channel.to_string();
                prefs.borrow().save();
                btn.set_sensitive(false);
                ul.set_text(tr("正在检查更新...", "Checking for updates..."));

                let c = core.clone();
                let ul_inner = ul.clone();
                let btn_weak = btn.downgrade();
                glib::MainContext::default().spawn_local(async move {
                    let raw = c.check_update(channel).await;
                    if let Ok(v) = serde_json::from_str::<serde_json::Value>(&raw) {
                        if v["has_update"].as_bool() == Some(true) {
                            let tag = v["tag_name"].as_str().unwrap_or("");
                            let url = v["download_url"].as_str().unwrap_or("");
                            ul_inner.set_text(&format!(
                                "{} {tag}: {url}",
                                tr("发现新版本", "New version available")
                            ));
                        } else {
                            ul_inner.set_text(tr("当前已是最新版本。", "You are up to date."));
                        }
                    } else {
                        ul_inner.set_text(tr("检查更新失败。", "Update check failed."));
                    }
                    if let Some(b) = btn_weak.upgrade() {
                        b.set_sensitive(true);
                    }
                });
            });
        }

        upd_box.append(&chan_dd);
        upd_box.append(&check_upd_btn);
        upd_box.append(&upd_lbl);
        upd_frame.set_child(Some(&upd_box));

        page.append(&pref_frame);
        page.append(&wan_frame);
        page.append(&upd_frame);
        scroller.set_child(Some(&page));
        scroller
    }

    fn launch_client_session(self: &Rc<Self>, target: &str, pin: &str, alias: &str) {
        let cfg_dir = app_config_dir();
        let port = self.prefs.borrow().host_port;
        let q_mode = self.prefs.borrow().quality_mode;

        match RemotePeerSession::connect(target, port, pin, Some(&cfg_dir), q_mode) {
            Ok(session) => {
                self.device_book.upsert(target, alias, pin, "", "");
                self.refresh_device_book(None);
                let win_ctrl =
                    SessionWindowController::present(&self.app, session, self.prefs.clone());
                self.active_sessions.borrow_mut().push(win_ctrl);
            }
            Err(err) => {
                self.host_status_label.set_text(&err);
            }
        }
    }

    fn refresh_identity_and_status(&self) {
        let snap = self.core.identity_snapshot();
        if !snap.formatted_code.is_empty() {
            self.code_label.set_text(&snap.formatted_code);
        }
        let pin = self.host_ctrl.active_pin();
        if !pin.is_empty() {
            self.pin_label.set_text(&pin);
        }
        let env = detect_host_environment();
        let mode_desc = match env.backend_kind {
            HostBackendKind::X11 => tr("X11 原生单窗 + 整屏受控就绪", "X11 Single-Window & Full-Screen Ready"),
            HostBackendKind::WaylandGnomeExtension => tr(
                "GNOME Wayland 单窗扩展 + 整屏受控就绪",
                "GNOME Wayland Single-Window & Full-Screen Ready",
            ),
            HostBackendKind::WaylandPortalStandard => tr(
                "Wayland 标准 Portal 整屏受控就绪（启用 GNOME 扩展可解锁单窗模式）",
                "Wayland Portal Full-Screen Ready (enable GNOME Extension for Single-Window)",
            ),
        };
        if self.host_ctrl.is_running() {
            self.host_status_label.set_text(&format!(
                "UDP :{} · {} · {}",
                self.host_ctrl.active_port(),
                mode_desc,
                if snap.coord_status.is_empty() {
                    "WAN Ready"
                } else {
                    &snap.coord_status
                }
            ));
        } else {
            self.host_status_label
                .set_text(tr("受控服务已暂停（仅作为控制端运行）", "Host sharing paused (Controller only)"));
        }
    }

    fn refresh_lan_peers(self: &Rc<Self>) {
        while let Some(child) = self.lan_list_box.first_child() {
            self.lan_list_box.remove(&child);
        }
        let peers = self.core.list_discovered_peers();
        if peers.is_empty() {
            let empty = gtk4::Label::new(Some(tr(
                "正在监听局域网内的其他 OpenUU 设备...",
                "Scanning LAN for OpenUU devices...",
            )));
            empty.set_margin_top(12);
            empty.set_margin_bottom(12);
            empty.add_css_class("dim-label");
            self.lan_list_box.append(&empty);
            return;
        }

        for peer in peers {
            let row = gtk4::Box::new(gtk4::Orientation::Horizontal, 12);
            row.set_margin_top(8);
            row.set_margin_bottom(8);
            row.set_margin_start(12);
            row.set_margin_end(12);

            let info = gtk4::Box::new(gtk4::Orientation::Vertical, 2);
            info.set_hexpand(true);
            let name = gtk4::Label::new(Some(&format!("{} ({})", peer.device_name, peer.os)));
            name.set_xalign(0.0);
            name.add_css_class("heading");

            let target = peer.preferred_target();
            let sub = gtk4::Label::new(Some(&target));
            sub.set_xalign(0.0);
            sub.add_css_class("dim-label");
            info.append(&name);
            info.append(&sub);

            let pin_entry = gtk4::PasswordEntry::new();
            pin_entry.set_placeholder_text(Some("PIN"));
            let btn = gtk4::Button::with_label(tr("连接", "Connect"));
            btn.add_css_class("suggested-action");

            let m = self.clone();
            let alias = peer.device_name.clone();
            let pe = pin_entry.clone();
            btn.connect_clicked(move |_| {
                let p = pe.text().trim().to_string();
                m.launch_client_session(&target, &p, &alias);
            });

            row.append(&info);
            row.append(&pin_entry);
            row.append(&btn);
            self.lan_list_box.append(&row);
        }
    }

    fn refresh_device_book(self: &Rc<Self>, probes: Option<&[DeviceProbeResult]>) {
        while let Some(child) = self.book_list_box.first_child() {
            self.book_list_box.remove(&child);
        }
        let saved = self.device_book.list();
        if saved.is_empty() {
            let empty = gtk4::Label::new(Some(tr("暂无已保存的设备。", "No saved devices yet.")));
            empty.set_margin_top(16);
            empty.set_margin_bottom(16);
            empty.add_css_class("dim-label");
            self.book_list_box.append(&empty);
            return;
        }

        for dev in saved {
            let row = gtk4::Box::new(gtk4::Orientation::Horizontal, 12);
            row.set_margin_top(8);
            row.set_margin_bottom(8);
            row.set_margin_start(12);
            row.set_margin_end(12);

            let online_badge = probes
                .and_then(|list| list.iter().find(|p| p.id == dev.id))
                .map(|p| {
                    if p.online {
                        format!(" [Online · {}]", p.via)
                    } else {
                        " [Offline]".to_string()
                    }
                })
                .unwrap_or_default();

            let info = gtk4::Box::new(gtk4::Orientation::Vertical, 2);
            info.set_hexpand(true);
            let name = gtk4::Label::new(Some(&format!("{}{online_badge}", dev.alias)));
            name.set_xalign(0.0);
            name.add_css_class("heading");
            let sub = gtk4::Label::new(Some(&dev.target));
            sub.set_xalign(0.0);
            sub.add_css_class("dim-label");
            info.append(&name);
            info.append(&sub);

            let conn_btn = gtk4::Button::with_label(tr("连接", "Connect"));
            conn_btn.add_css_class("suggested-action");
            let del_btn = gtk4::Button::with_label(tr("移除", "Remove"));

            {
                let m = self.clone();
                let t = dev.target.clone();
                let p = dev.pin.clone();
                let a = dev.alias.clone();
                conn_btn.connect_clicked(move |_| {
                    m.launch_client_session(&t, &p, &a);
                });
            }
            {
                let m = self.clone();
                let id = dev.id.clone();
                del_btn.connect_clicked(move |_| {
                    m.device_book.remove(&id);
                    m.refresh_device_book(None);
                });
            }

            row.append(&info);
            row.append(&conn_btn);
            row.append(&del_btn);
            self.book_list_box.append(&row);
        }
    }

    fn refresh_permissions_and_trusted(self: &Rc<Self>) {
        let env = detect_host_environment();
        let summary = format!(
            "• {}: {} ({})\n• {}: {}\n• {}: {}",
            tr("当前显示协议", "Session Type"),
            env.session_type.to_uppercase(),
            if env.desktop_env.is_empty() {
                "Linux Desktop"
            } else {
                &env.desktop_env
            },
            tr("整屏桌面远控", "Full-Screen Host"),
            if env.has_screen_capture {
                tr("已就绪", "Ready")
            } else {
                tr("未检测到图形会话", "No GUI display")
            },
            tr("单应用独立窗口模式", "Single-App Window Mode"),
            if env.supports_single_window {
                tr("已完整解锁（支持单窗推流、弹窗跟踪与远程缩放）", "Unlocked (per-window capture, popups & remote resize)")
            } else if env.is_gnome_wayland {
                tr("待启用 GNOME 伴生扩展（点击下方按钮一键安装）", "Pending GNOME Extension (click button below)")
            } else {
                tr("当前非 GNOME Wayland 会话仅支持标准 Portal 整屏模式", "Portal Full-Screen active on this Wayland compositor")
            }
        );
        self.perm_summary_label.set_text(&summary);

        while let Some(child) = self.trusted_list_box.first_child() {
            self.trusted_list_box.remove(&child);
        }
        let snap = self.core.identity_snapshot();
        if snap.trusted_peers.is_empty() {
            let empty = gtk4::Label::new(Some(tr("暂无已授权免密信任设备。", "No trusted peers.")));
            empty.set_margin_top(12);
            empty.set_margin_bottom(12);
            empty.add_css_class("dim-label");
            self.trusted_list_box.append(&empty);
            return;
        }
        for peer in snap.trusted_peers {
            let row = gtk4::Box::new(gtk4::Orientation::Horizontal, 12);
            row.set_margin_top(8);
            row.set_margin_bottom(8);
            row.set_margin_start(12);
            row.set_margin_end(12);

            let lbl = gtk4::Label::new(Some(&format!("{} ({})", peer.device_name, peer.device_id)));
            lbl.set_hexpand(true);
            lbl.set_xalign(0.0);

            let rev_btn = gtk4::Button::with_label(tr("撤销信任", "Revoke"));
            let m = self.clone();
            let did = peer.device_id.clone();
            rev_btn.connect_clicked(move |_| {
                let _ = m.core.remove_trusted_peer(&did);
                m.refresh_permissions_and_trusted();
            });

            row.append(&lbl);
            row.append(&rev_btn);
            self.trusted_list_box.append(&row);
        }
    }

    fn copy_to_clipboard(&self, text: &str) {
        if let Some(display) = gdk::Display::default() {
            display.clipboard().set_text(text);
        }
    }
}

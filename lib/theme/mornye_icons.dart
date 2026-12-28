import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/mornye_theme.dart';

/// [CupertinoIcons.arrow_right] that points the other way in right-to-left
/// layouts, as the chevrons [CupertinoIcons.back] and
/// [CupertinoIcons.forward] do.
const IconData mornyeArrowForward = IconData(
  0xf50a,
  fontFamily: CupertinoIcons.iconFont,
  fontPackage: CupertinoIcons.iconFontPackage,
  matchTextDirection: true,
);

/// Cupertino counterparts for the shared Settings and extension UI symbols.
/// Directional chevrons use the glyphs that mirror in right-to-left layouts
/// ([CupertinoIcons.back], not [CupertinoIcons.chevron_back]).
IconData mornyeIconFor(IconData icon) {
  if (icon.fontFamily == CupertinoIcons.iconFont) return icon;
  // The switch compares each pattern in turn; rows look icons up per build.
  return _mornyeIcons[icon] ??= _cupertinoFor(icon);
}

final _mornyeIcons = <IconData, IconData>{};

IconData _cupertinoFor(IconData icon) {
  return switch (icon) {
    Icons.extension ||
    Icons.extension_outlined ||
    Icons.extension_rounded ||
    Icons.apps ||
    Icons.grid_view ||
    Icons.grid_view_outlined ||
    Icons.grid_view_rounded => CupertinoIcons.square_grid_2x2,
    Icons.palette_outlined ||
    Icons.color_lens_outlined => CupertinoIcons.paintbrush,
    Icons.library_music ||
    Icons.library_music_outlined ||
    Icons.playlist_play_outlined ||
    Icons.queue_music_outlined => CupertinoIcons.music_note_list,
    Icons.sell_outlined ||
    Icons.label_outline ||
    Icons.tag => CupertinoIcons.tag,
    Icons.lyrics ||
    Icons.lyrics_outlined ||
    Icons.subtitles_outlined ||
    Icons.forum_outlined => CupertinoIcons.quote_bubble,
    Icons.download ||
    Icons.download_outlined ||
    Icons.file_download_outlined ||
    Icons.downloading_outlined => CupertinoIcons.arrow_down_circle,
    Icons.folder_outlined ||
    Icons.folder_open ||
    Icons.folder_special ||
    Icons.folder_special_outlined ||
    Icons.drive_file_move_outlined => CupertinoIcons.folder,
    Icons.create_new_folder_outlined => CupertinoIcons.folder_badge_plus,
    Icons.storage_outlined ||
    Icons.sd_storage_outlined ||
    Icons.memory_outlined ||
    Icons.usb_rounded => CupertinoIcons.tray,
    Icons.settings_backup_restore ||
    Icons.history ||
    Icons.history_toggle_off_outlined => CupertinoIcons.clock,
    Icons.article_outlined ||
    Icons.source_outlined ||
    Icons.insert_drive_file_outlined => CupertinoIcons.doc_text,
    Icons.favorite_outline || Icons.favorite_border => CupertinoIcons.heart,
    Icons.favorite => CupertinoIcons.heart_fill,
    Icons.push_pin_outlined => CupertinoIcons.pin,
    // The filled pin marks Unpin, as the slashed pin does in Mornye.
    Icons.push_pin => CupertinoIcons.pin_slash,
    Icons.vertical_align_top => CupertinoIcons.arrow_up_to_line,
    Icons.vertical_align_bottom => CupertinoIcons.arrow_down_to_line,
    Icons.vertical_align_center => CupertinoIcons.arrow_up_arrow_down,
    Icons.arrow_back || Icons.chevron_left => CupertinoIcons.back,
    Icons.chevron_right => CupertinoIcons.forward,
    Icons.arrow_forward || Icons.arrow_forward_rounded => mornyeArrowForward,
    Icons.restart_alt ||
    Icons.restart_alt_rounded => CupertinoIcons.arrow_counterclockwise,
    Icons.cast || Icons.cast_connected => CupertinoIcons.tv,
    Icons.translate_rounded => CupertinoIcons.globe,
    Icons.delete || Icons.delete_rounded => CupertinoIcons.trash,
    Icons.more_vert || Icons.more_vert_rounded => CupertinoIcons.ellipsis,
    Icons.more_horiz || Icons.more_horiz_rounded => CupertinoIcons.ellipsis,
    Icons.pause || Icons.pause_rounded => CupertinoIcons.pause_fill,
    Icons.skip_next || Icons.skip_next_rounded => CupertinoIcons.forward_fill,
    Icons.skip_previous ||
    Icons.skip_previous_rounded => CupertinoIcons.backward_fill,
    Icons.repeat || Icons.repeat_rounded => CupertinoIcons.repeat,
    Icons.repeat_one || Icons.repeat_one_rounded => CupertinoIcons.repeat_1,
    Icons.volume_up || Icons.volume_up_rounded => CupertinoIcons.volume_up,
    Icons.volume_off || Icons.volume_off_rounded => CupertinoIcons.volume_off,
    Icons.trending_up => CupertinoIcons.arrow_up_right,
    Icons.priority_high_rounded => CupertinoIcons.exclamationmark,
    Icons.campaign_rounded => CupertinoIcons.speaker_2,
    Icons.mic_none || Icons.mic_none_outlined => CupertinoIcons.mic,
    Icons.new_releases_outlined => CupertinoIcons.star_circle,
    Icons.link_off => CupertinoIcons.minus_circle,
    Icons.gpp_maybe_outlined => CupertinoIcons.exclamationmark_shield,
    Icons.person_rounded => CupertinoIcons.person,
    Icons.queue_music_rounded => CupertinoIcons.music_note_list,
    Icons.music_note_rounded => CupertinoIcons.music_note,
    Icons.album_rounded => CupertinoIcons.square_stack,
    Icons.folder || Icons.folder_rounded => CupertinoIcons.folder,
    Icons.clear || Icons.clear_rounded => CupertinoIcons.xmark,
    Icons.edit || Icons.edit_rounded => CupertinoIcons.pencil,
    Icons.save ||
    Icons.save_outlined ||
    Icons.save_rounded => CupertinoIcons.square_arrow_down,
    Icons.playlist_remove => CupertinoIcons.text_badge_minus,
    Icons.lyrics_rounded => CupertinoIcons.quote_bubble,
    Icons.headphones || Icons.headphones_outlined => CupertinoIcons.headphones,
    Icons.equalizer ||
    Icons.equalizer_rounded => CupertinoIcons.slider_horizontal_3,
    Icons.bar_chart || Icons.bar_chart_rounded => CupertinoIcons.chart_bar,
    Icons.auto_graph => CupertinoIcons.chart_bar,
    Icons.schedule || Icons.access_time => CupertinoIcons.clock,
    Icons.location_on || Icons.location_on_outlined => CupertinoIcons.location,
    Icons.confirmation_number_outlined => CupertinoIcons.ticket,
    Icons.verified || Icons.verified_outlined => CupertinoIcons.checkmark_seal,
    Icons.lock || Icons.lock_outline => CupertinoIcons.lock,
    Icons.lock_open || Icons.lock_open_outlined => CupertinoIcons.lock_open,
    Icons.visibility || Icons.visibility_outlined => CupertinoIcons.eye,
    Icons.visibility_off ||
    Icons.visibility_off_outlined => CupertinoIcons.eye_slash,
    Icons.keyboard || Icons.keyboard_outlined => CupertinoIcons.keyboard,
    Icons.qr_code || Icons.qr_code_2 => CupertinoIcons.qrcode,
    Icons.qr_code_scanner => CupertinoIcons.qrcode_viewfinder,
    Icons.download_done ||
    Icons.download_done_rounded => CupertinoIcons.checkmark_alt_circle,
    Icons.file_upload_outlined ||
    Icons.upload_outlined => CupertinoIcons.arrow_up_circle,
    Icons.restore ||
    Icons.restore_rounded => CupertinoIcons.arrow_counterclockwise,
    Icons.delete_forever_outlined => CupertinoIcons.trash,
    Icons.add_rounded => CupertinoIcons.add,
    Icons.remove || Icons.remove_rounded => CupertinoIcons.minus,
    Icons.expand_more ||
    Icons.keyboard_arrow_down => CupertinoIcons.chevron_down,
    Icons.expand_less || Icons.keyboard_arrow_up => CupertinoIcons.chevron_up,
    Icons.sort || Icons.sort_rounded => CupertinoIcons.arrow_up_arrow_down,
    Icons.star || Icons.star_rounded => CupertinoIcons.star_fill,
    Icons.star_border || Icons.star_outline => CupertinoIcons.star,
    Icons.warning_outlined => CupertinoIcons.exclamationmark_triangle,
    Icons.error || Icons.error_rounded => CupertinoIcons.exclamationmark_circle,
    Icons.info || Icons.info_rounded => CupertinoIcons.info,
    Icons.search_rounded => CupertinoIcons.search,
    Icons.home ||
    Icons.home_outlined ||
    Icons.home_rounded => CupertinoIcons.house,
    Icons.library_music_rounded => CupertinoIcons.music_note_list,
    Icons.settings_rounded => CupertinoIcons.gear_alt,
    Icons.dark_mode_outlined => CupertinoIcons.moon,
    Icons.light_mode_outlined => CupertinoIcons.sun_max,
    Icons.brightness_auto_outlined => CupertinoIcons.circle_lefthalf_fill,
    Icons.audiotrack_outlined => CupertinoIcons.music_note,
    Icons.speaker || Icons.speaker_outlined => CupertinoIcons.hifispeaker,
    Icons.bluetooth => CupertinoIcons.bluetooth,
    Icons.usb => CupertinoIcons.tray,
    Icons.bolt || Icons.flash_on => CupertinoIcons.bolt,
    Icons.close || Icons.close_rounded => CupertinoIcons.xmark,
    Icons.play_arrow || Icons.play_arrow_rounded => CupertinoIcons.play_fill,
    Icons.shuffle => CupertinoIcons.shuffle,
    Icons.playlist_add || Icons.queue_music => CupertinoIcons.text_badge_plus,
    Icons.edit_outlined => CupertinoIcons.pencil,
    Icons.edit_note => CupertinoIcons.pencil_ellipsis_rectangle,
    Icons.fingerprint => CupertinoIcons.number,
    Icons.playlist_add_check ||
    Icons.playlist_add_check_circle => CupertinoIcons.text_badge_checkmark,
    Icons.add_circle_outline => CupertinoIcons.add_circled,
    Icons.format_list_numbered => CupertinoIcons.list_number,
    Icons.checklist || Icons.view_list => CupertinoIcons.list_bullet,
    Icons.calendar_today_outlined ||
    Icons.date_range ||
    Icons.today ||
    Icons.event_outlined => CupertinoIcons.calendar,
    Icons.preview_outlined => CupertinoIcons.doc_text_search,
    Icons.check || Icons.check_rounded => CupertinoIcons.checkmark,
    Icons.download_for_offline_outlined => CupertinoIcons.arrow_down_circle,
    Icons.call_split => CupertinoIcons.arrow_branch,
    Icons.download_rounded => CupertinoIcons.arrow_down,
    Icons.save_alt => CupertinoIcons.square_arrow_down,
    Icons.info_outline => CupertinoIcons.info,
    Icons.settings || Icons.settings_outlined => CupertinoIcons.gear_alt,
    Icons.tune ||
    Icons.tune_outlined ||
    Icons.tune_rounded ||
    Icons.table_chart_outlined => CupertinoIcons.slider_horizontal_3,
    Icons.build || Icons.build_outlined => CupertinoIcons.wrench,
    Icons.people_alt_outlined ||
    Icons.people_outline => CupertinoIcons.person_2,
    Icons.person ||
    Icons.person_outline ||
    Icons.person_outline_rounded ||
    Icons.person_search_outlined => CupertinoIcons.person,
    Icons.group_remove_outlined =>
      CupertinoIcons.person_crop_circle_badge_xmark,
    Icons.photo_size_select_large_outlined ||
    Icons.image_outlined ||
    Icons.wallpaper => CupertinoIcons.photo,
    Icons.photo_library_outlined => CupertinoIcons.photo_on_rectangle,
    Icons.compress_outlined => CupertinoIcons.arrow_down_right_arrow_up_left,
    Icons.segment_outlined => CupertinoIcons.text_alignleft,
    Icons.graphic_eq ||
    Icons.graphic_eq_outlined ||
    Icons.graphic_eq_rounded => CupertinoIcons.waveform,
    Icons.filter_alt_outlined ||
    Icons.filter_list ||
    Icons.filter_list_outlined => CupertinoIcons.line_horizontal_3_decrease,
    Icons.travel_explore ||
    Icons.language ||
    Icons.language_outlined ||
    Icons.public ||
    Icons.translate ||
    Icons.translate_outlined => CupertinoIcons.globe,
    Icons.text_fields ||
    Icons.text_fields_outlined => CupertinoIcons.textformat,
    Icons.record_voice_over_outlined => CupertinoIcons.mic,
    Icons.music_note ||
    Icons.audio_file_outlined ||
    Icons.audiotrack ||
    Icons.music_note_outlined => CupertinoIcons.music_note,
    Icons.speed ||
    Icons.speed_outlined ||
    Icons.speed_rounded => CupertinoIcons.gauge,
    Icons.auto_fix_high ||
    Icons.auto_fix_high_outlined ||
    Icons.auto_awesome ||
    Icons.auto_awesome_outlined => CupertinoIcons.wand_stars,
    Icons.wifi => CupertinoIcons.wifi,
    Icons.signal_cellular_alt => CupertinoIcons.antenna_radiowaves_left_right,
    Icons.cloud || Icons.cloud_outlined => CupertinoIcons.cloud,
    Icons.cloud_upload_outlined => CupertinoIcons.cloud_upload,
    Icons.high_quality => CupertinoIcons.hifispeaker,
    Icons.spatial_audio_outlined => CupertinoIcons.headphones,
    Icons.four_k => CupertinoIcons.waveform,
    Icons.dynamic_feed_outlined ||
    Icons.tab_outlined => CupertinoIcons.square_on_square,
    Icons.security || Icons.security_outlined => CupertinoIcons.lock_shield,
    Icons.lan_outlined || Icons.link => CupertinoIcons.link,
    Icons.sync ||
    Icons.sync_rounded ||
    Icons.autorenew_rounded => CupertinoIcons.arrow_2_circlepath,
    Icons.refresh ||
    Icons.refresh_rounded ||
    Icons.update ||
    Icons.system_update ||
    Icons.system_update_outlined => CupertinoIcons.arrow_clockwise,
    Icons.undo => CupertinoIcons.arrow_uturn_left,
    Icons.content_copy_outlined ||
    Icons.content_copy_rounded ||
    Icons.copy_all_rounded ||
    Icons.copy_outlined ||
    Icons.copy_rounded ||
    Icons.copy => CupertinoIcons.doc_on_doc,
    Icons.swap_horiz ||
    Icons.swap_horiz_rounded ||
    Icons.compare_arrows ||
    Icons.difference_outlined ||
    Icons.alt_route => CupertinoIcons.arrow_right_arrow_left,
    Icons.cleaning_services_outlined => CupertinoIcons.sparkles,
    Icons.delete_outline ||
    Icons.delete_forever ||
    Icons.delete_sweep_outlined => CupertinoIcons.trash,
    Icons.open_in_new ||
    Icons.open_in_new_rounded ||
    Icons.open_in_browser => CupertinoIcons.arrow_up_right_square,
    Icons.play_circle_outline => CupertinoIcons.play_circle,
    Icons.share ||
    Icons.share_outlined ||
    Icons.ios_share => CupertinoIcons.share,
    Icons.brightness_2 || Icons.dark_mode => CupertinoIcons.moon,
    Icons.light_mode => CupertinoIcons.sun_max,
    Icons.contrast ||
    Icons.brightness_auto => CupertinoIcons.circle_lefthalf_fill,
    Icons.animation => CupertinoIcons.play_rectangle,
    Icons.blur_on => CupertinoIcons.drop,
    Icons.new_releases => CupertinoIcons.star_circle,
    Icons.bug_report || Icons.bug_report_outlined => CupertinoIcons.ant,
    Icons.timer_outlined => CupertinoIcons.timer,
    Icons.timer_off_outlined => CupertinoIcons.timer,
    Icons.mic => CupertinoIcons.mic_fill,
    Icons.bedtime_outlined => CupertinoIcons.moon_zzz,
    Icons.explore_outlined => CupertinoIcons.compass,
    Icons.vpn_key_outlined ||
    Icons.screen_lock_portrait_outlined => CupertinoIcons.lock,
    Icons.bookmark_outline => CupertinoIcons.bookmark,
    Icons.low_priority => CupertinoIcons.sort_down,
    Icons.search || Icons.manage_search => CupertinoIcons.search,
    Icons.add => CupertinoIcons.add,
    Icons.code => CupertinoIcons.chevron_left_slash_chevron_right,
    Icons.lightbulb_outline => CupertinoIcons.lightbulb,
    Icons.telegram => CupertinoIcons.paperplane,
    Icons.album || Icons.album_outlined => CupertinoIcons.square_stack,
    Icons.category_outlined => CupertinoIcons.guitars,
    Icons.playlist_play => CupertinoIcons.music_note_list,
    Icons.video_library ||
    Icons.video_library_outlined ||
    Icons.smart_display_outlined => CupertinoIcons.play_rectangle,
    // Artists already take the microphone.
    Icons.podcasts => CupertinoIcons.antenna_radiowaves_left_right,
    Icons.radio ||
    Icons.radio_outlined => CupertinoIcons.dot_radiowaves_left_right,
    Icons.auto_stories_outlined || Icons.menu_book => CupertinoIcons.book,
    Icons.monitor_heart_outlined => CupertinoIcons.waveform_path_ecg,
    Icons.warning_amber_rounded ||
    Icons.warning_amber_outlined => CupertinoIcons.exclamationmark_triangle,
    Icons.error_outline => CupertinoIcons.exclamationmark_circle,
    Icons.cancel_outlined => CupertinoIcons.xmark_circle,
    Icons.check_circle ||
    Icons.check_circle_outline => CupertinoIcons.checkmark_circle,
    Icons.help_outline => CupertinoIcons.question_circle,
    Icons.phone_android => CupertinoIcons.device_phone_portrait,
    // Cupertino has no glyph of several devices.
    Icons.computer || Icons.devices => CupertinoIcons.desktopcomputer,
    Icons.hub_outlined => CupertinoIcons.link,
    Icons.campaign_outlined => CupertinoIcons.speaker_2,
    Icons.drag_handle => CupertinoIcons.line_horizontal_3,
    Icons.swap_vert ||
    Icons.swap_vert_rounded => CupertinoIcons.arrow_up_arrow_down,
    Icons.file_open_outlined => CupertinoIcons.doc,
    Icons.directions_car => CupertinoIcons.car_detailed,
    _ => _moreCupertinoFor(icon),
  };
}

/// The rest of the app's glyphs, by subject.
IconData _moreCupertinoFor(IconData icon) {
  return switch (icon) {
    // Arrows, chevrons and window shapes.
    Icons.arrow_back_rounded ||
    Icons.chevron_left_rounded => CupertinoIcons.back,
    Icons.chevron_right_rounded => CupertinoIcons.forward,
    Icons.expand_more_rounded ||
    Icons.keyboard_arrow_down_rounded ||
    Icons.arrow_drop_down => CupertinoIcons.chevron_down,
    Icons.unfold_more => CupertinoIcons.chevron_up_chevron_down,
    Icons.arrow_upward => CupertinoIcons.arrow_up,
    Icons.arrow_downward ||
    Icons.arrow_downward_rounded => CupertinoIcons.arrow_down,
    Icons.south_west => CupertinoIcons.arrow_down_left,
    Icons.south_east => CupertinoIcons.arrow_down_right,
    Icons.fullscreen ||
    Icons.open_in_full => CupertinoIcons.arrow_up_left_arrow_down_right,
    Icons.close_fullscreen => CupertinoIcons.arrow_down_right_arrow_up_left,
    Icons.fit_screen_outlined => CupertinoIcons.viewfinder,
    Icons.width_full_outlined => CupertinoIcons.arrow_left_right,
    Icons.minimize => CupertinoIcons.minus,
    Icons.crop_square => CupertinoIcons.square,
    Icons.crop_portrait => CupertinoIcons.device_phone_portrait,
    Icons.crop_landscape => CupertinoIcons.rectangle,
    Icons.filter_none => CupertinoIcons.square_on_square,
    Icons.picture_in_picture_alt_outlined =>
      CupertinoIcons.rectangle_on_rectangle,
    Icons.rounded_corner => CupertinoIcons.app,
    Icons.undo_rounded => CupertinoIcons.arrow_uturn_left,
    Icons.transform => CupertinoIcons.arrow_2_squarepath,
    Icons.sync_alt ||
    Icons.compare_arrows_rounded => CupertinoIcons.arrow_right_arrow_left,
    Icons.sync_outlined => CupertinoIcons.arrow_2_circlepath,
    Icons.alt_route_outlined => CupertinoIcons.arrow_branch,
    Icons.exit_to_app_rounded => CupertinoIcons.square_arrow_right,
    Icons.keyboard_return => CupertinoIcons.return_icon,
    // Playback and sound.
    Icons.stop => CupertinoIcons.stop_fill,
    Icons.stop_circle_outlined => CupertinoIcons.stop_circle,
    Icons.play_circle_fill ||
    Icons.play_circle_fill_rounded => CupertinoIcons.play_circle_fill,
    Icons.play_circle_outline_rounded => CupertinoIcons.play_circle,
    Icons.pause_circle_filled_rounded => CupertinoIcons.pause_circle_fill,
    Icons.pause_circle_outline => CupertinoIcons.pause_circle,
    Icons.replay || Icons.replay_rounded => CupertinoIcons.gobackward,
    Icons.forward_30 => CupertinoIcons.goforward_30,
    Icons.fast_forward_outlined => CupertinoIcons.forward_fill,
    Icons.shuffle_rounded => CupertinoIcons.shuffle,
    Icons.all_inclusive => CupertinoIcons.infinite,
    Icons.volume_up_outlined => CupertinoIcons.speaker_2,
    Icons.volume_off_outlined => CupertinoIcons.speaker_slash,
    Icons.volume_down_rounded => CupertinoIcons.speaker_1,
    Icons.volume_mute_rounded => CupertinoIcons.speaker,
    Icons.surround_sound ||
    Icons.surround_sound_outlined => CupertinoIcons.speaker_3,
    Icons.speaker_group_outlined ||
    Icons.high_quality_outlined ||
    Icons.high_quality_rounded => CupertinoIcons.hifispeaker,
    Icons.hearing => CupertinoIcons.ear,
    Icons.mic_off || Icons.voice_over_off_outlined => CupertinoIcons.mic_slash,
    Icons.multitrack_audio => CupertinoIcons.waveform,
    Icons.show_chart ||
    Icons.waves ||
    Icons.waves_outlined => CupertinoIcons.waveform_path,
    Icons.multiline_chart ||
    Icons.multiline_chart_rounded => CupertinoIcons.graph_square,
    Icons.linear_scale => CupertinoIcons.slider_horizontal_below_rectangle,
    Icons.compress => CupertinoIcons.rectangle_compress_vertical,
    Icons.music_off ||
    Icons.music_off_outlined ||
    Icons.audio_file ||
    Icons.audio_file_rounded => CupertinoIcons.music_note,
    Icons.motion_photos_on_outlined => CupertinoIcons.smallcircle_circle,
    Icons.sensors => CupertinoIcons.dot_radiowaves_left_right,
    Icons.rss_feed => CupertinoIcons.dot_radiowaves_right,
    Icons.live_tv_outlined || Icons.tv => CupertinoIcons.tv,
    // Lists, songs and collections.
    Icons.playlist_add_rounded => CupertinoIcons.text_badge_plus,
    Icons.playlist_play_rounded => CupertinoIcons.music_note_list,
    Icons.clear_all ||
    Icons.clear_all_rounded => CupertinoIcons.text_badge_xmark,
    Icons.library_add_outlined => CupertinoIcons.rectangle_stack_badge_plus,
    Icons.format_list_bulleted || Icons.list => CupertinoIcons.list_bullet,
    Icons.list_alt_outlined => CupertinoIcons.list_bullet_below_rectangle,
    Icons.table_rows_outlined => CupertinoIcons.rectangle_grid_1x2,
    Icons.view_column_outlined => CupertinoIcons.rectangle_split_3x1,
    Icons.widgets_outlined ||
    Icons.auto_awesome_mosaic_outlined => CupertinoIcons.rectangle_3_offgrid,
    Icons.splitscreen_outlined => CupertinoIcons.square_split_1x2,
    Icons.apps_outlined ||
    Icons.extension_off => CupertinoIcons.square_grid_2x2,
    Icons.reorder || Icons.drag_indicator => CupertinoIcons.line_horizontal_3,
    Icons.rule => CupertinoIcons.square_stack_3d_down_dottedline,
    Icons.select_all ||
    Icons.done_all ||
    Icons.offline_pin => CupertinoIcons.checkmark_circle,
    Icons.deselect || Icons.cloud_off_outlined => CupertinoIcons.xmark_circle,
    Icons.remove_done ||
    Icons.circle_outlined ||
    Icons.radio_button_unchecked => CupertinoIcons.circle,
    Icons.fiber_manual_record => CupertinoIcons.circle_fill,
    Icons.remove_circle_outline ||
    Icons.link_off_rounded => CupertinoIcons.minus_circle,
    Icons.add_circle_outline_rounded => CupertinoIcons.add_circled,
    Icons.favorite_rounded => CupertinoIcons.heart_fill,
    Icons.volunteer_activism_rounded => CupertinoIcons.heart,
    Icons.star_outline_rounded => CupertinoIcons.star,
    Icons.bookmark || Icons.bookmark_rounded => CupertinoIcons.bookmark_fill,
    Icons.bookmark_add_outlined => CupertinoIcons.bookmark,
    Icons.label_outline_rounded => CupertinoIcons.tag,
    Icons.interests_outlined ||
    Icons.join_inner => CupertinoIcons.square_on_circle,
    // Files, downloads and storage.
    Icons.folder_open_outlined ||
    Icons.folder_open_rounded ||
    Icons.folder_copy_outlined => CupertinoIcons.folder,
    Icons.create_new_folder => CupertinoIcons.folder_badge_plus,
    Icons.folder_off ||
    Icons.folder_off_outlined ||
    Icons.folder_delete_outlined => CupertinoIcons.folder_badge_minus,
    Icons.description_outlined || Icons.copyright => CupertinoIcons.doc_text,
    Icons.scanner => CupertinoIcons.doc_text_viewfinder,
    Icons.content_paste ||
    Icons.content_paste_rounded ||
    Icons.content_paste_go ||
    Icons.paste => CupertinoIcons.doc_on_clipboard,
    Icons.inventory_2_outlined => CupertinoIcons.archivebox,
    Icons.downloading_rounded ||
    Icons.system_update_rounded ||
    Icons.system_update_alt => CupertinoIcons.arrow_down_circle,
    Icons.download_done_outlined => CupertinoIcons.checkmark_alt_circle,
    Icons.save_as_outlined ||
    Icons.save_alt_rounded => CupertinoIcons.square_arrow_down,
    Icons.cloud_download ||
    Icons.cloud_download_outlined => CupertinoIcons.cloud_download,
    Icons.backup => CupertinoIcons.cloud_upload,
    Icons.storage || Icons.memory => CupertinoIcons.tray,
    Icons.dns_outlined => CupertinoIcons.tray_2,
    // Pictures and text.
    Icons.image ||
    Icons.broken_image ||
    Icons.hide_image_outlined ||
    Icons.image_search_outlined ||
    Icons.photo_size_select_actual_outlined => CupertinoIcons.photo,
    Icons.camera_alt_outlined => CupertinoIcons.camera,
    Icons.zoom_in => CupertinoIcons.zoom_in,
    Icons.blur_linear => CupertinoIcons.drop,
    Icons.palette_rounded => CupertinoIcons.paintbrush,
    Icons.auto_awesome_rounded => CupertinoIcons.wand_stars,
    Icons.title_rounded => CupertinoIcons.textformat,
    Icons.format_size ||
    Icons.format_size_rounded => CupertinoIcons.textformat_size,
    Icons.font_download_outlined => CupertinoIcons.textformat_alt,
    Icons.sort_by_alpha => CupertinoIcons.textformat_abc,
    Icons.format_quote_outlined => CupertinoIcons.text_quote,
    Icons.short_text ||
    Icons.short_text_rounded ||
    Icons.notes ||
    Icons.notes_rounded ||
    Icons.format_align_left => CupertinoIcons.text_alignleft,
    Icons.format_align_center => CupertinoIcons.text_aligncenter,
    Icons.straighten_outlined => CupertinoIcons.resize_h,
    Icons.edit_note_outlined => CupertinoIcons.pencil_ellipsis_rectangle,
    Icons.menu_book_outlined => CupertinoIcons.book,
    Icons.data_object => CupertinoIcons.chevron_left_slash_chevron_right,
    Icons.numbers => CupertinoIcons.number,
    Icons.backspace_outlined => CupertinoIcons.delete_left,
    // Search, links and the network.
    Icons.search_off || Icons.search_off_rounded => CupertinoIcons.search,
    Icons.travel_explore_rounded ||
    Icons.language_rounded => CupertinoIcons.globe,
    Icons.link_rounded || Icons.add_link || Icons.cable => CupertinoIcons.link,
    Icons.share_rounded => CupertinoIcons.share,
    Icons.send_outlined => CupertinoIcons.paperplane,
    Icons.chat_bubble_outline ||
    Icons.comment_outlined => CupertinoIcons.chat_bubble,
    Icons.qr_code_2_rounded => CupertinoIcons.qrcode,
    Icons.wifi_off || Icons.wifi_off_rounded => CupertinoIcons.wifi_slash,
    Icons.wifi_lock || Icons.network_check_outlined => CupertinoIcons.wifi,
    // Time, places and weather.
    Icons.history_rounded => CupertinoIcons.clock,
    Icons.timer_off => CupertinoIcons.timer,
    Icons.timelapse_outlined => CupertinoIcons.timelapse,
    Icons.hourglass_empty ||
    Icons.hourglass_empty_rounded ||
    Icons.hourglass_top ||
    Icons.hourglass_top_rounded ||
    Icons.hourglass_bottom => CupertinoIcons.hourglass,
    Icons.calendar_view_week_outlined ||
    Icons.event_repeat_outlined => CupertinoIcons.calendar,
    Icons.edit_calendar_outlined => CupertinoIcons.calendar_badge_plus,
    Icons.event_busy_outlined => CupertinoIcons.calendar_badge_minus,
    Icons.place_outlined => CupertinoIcons.placemark,
    Icons.map_outlined => CupertinoIcons.map,
    Icons.bedtime => CupertinoIcons.moon_fill,
    Icons.nights_stay_outlined => CupertinoIcons.moon_stars,
    Icons.wb_sunny_outlined => CupertinoIcons.sun_max,
    Icons.wb_twilight => CupertinoIcons.sunset,
    Icons.ac_unit => CupertinoIcons.snow,
    // People, devices and power.
    Icons.person_outlined ||
    Icons.person_outline_outlined => CupertinoIcons.person,
    Icons.account_circle_outlined => CupertinoIcons.person_crop_circle,
    Icons.groups_outlined => CupertinoIcons.person_3,
    Icons.phone_android_outlined ||
    Icons.smartphone_rounded ||
    Icons.send_to_mobile ||
    Icons.vibration => CupertinoIcons.device_phone_portrait,
    Icons.desktop_windows_outlined ||
    Icons.devices_outlined ||
    Icons.devices_other ||
    Icons.devices_other_outlined ||
    Icons.phonelink => CupertinoIcons.desktopcomputer,
    Icons.laptop_rounded => CupertinoIcons.device_laptop,
    Icons.bolt_outlined => CupertinoIcons.bolt,
    Icons.battery_charging_full => CupertinoIcons.battery_charging,
    Icons.airplanemode_active => CupertinoIcons.airplane,
    Icons.directions_run => CupertinoIcons.hare,
    Icons.work_outline => CupertinoIcons.briefcase,
    // States, warnings and the rest.
    Icons.notifications_outlined => CupertinoIcons.bell,
    Icons.notifications ||
    Icons.notifications_active => CupertinoIcons.bell_fill,
    Icons.error_outline_rounded => CupertinoIcons.exclamationmark_circle,
    Icons.priority_high => CupertinoIcons.exclamationmark,
    Icons.report_outlined || Icons.report_gmailerrorred_outlined =>
      CupertinoIcons.exclamationmark_octagon,
    Icons.sync_problem_outlined => CupertinoIcons.exclamationmark_triangle,
    Icons.block => CupertinoIcons.nosign,
    Icons.verified_user_outlined ||
    Icons.health_and_safety_outlined => CupertinoIcons.checkmark_shield,
    Icons.fact_check_outlined => CupertinoIcons.checkmark_rectangle,
    Icons.key_outlined || Icons.lock_rounded => CupertinoIcons.lock,
    Icons.waving_hand_rounded ||
    Icons.privacy_tip_outlined ||
    Icons.policy_outlined => CupertinoIcons.hand_raised,
    Icons.lightbulb_rounded ||
    Icons.psychology_outlined => CupertinoIcons.lightbulb,
    Icons.insights || Icons.insights_outlined => CupertinoIcons.chart_bar,
    Icons.donut_large_outlined => CupertinoIcons.chart_pie,
    Icons.local_fire_department_outlined => CupertinoIcons.flame,
    Icons.diamond_outlined => CupertinoIcons.suit_diamond,
    Icons.confirmation_number_rounded => CupertinoIcons.ticket,
    Icons.shopping_cart => CupertinoIcons.cart,
    // Preserve meaning for symbols without a Cupertino counterpart, such as
    // numbered download limits. An unrelated gear hides the action's purpose.
    _ => icon,
  };
}

extension MornyeIconContext on BuildContext {
  /// [icon] as-is, or its Cupertino counterpart when the Mornye theme is on.
  IconData adaptiveIcon(IconData icon) => isMornye ? mornyeIconFor(icon) : icon;
}

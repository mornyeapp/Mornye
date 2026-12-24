//! Per-device permissions (contract section 17): what a paired device or a
//! Subsonic app key may do on this host. Every path a device reaches asks
//! here first: Subsonic methods, forwarded `/mornye/v1` ops, uploads, the
//! frames it sends over the WebSocket and the pushes it receives. A name not
//! listed below needs every permission, so an op added later stays closed to
//! a narrowed device until it is listed here.

use crate::store::DeviceRecord;
use serde_json::{Map, Value, json};

/// While false, a Subsonic app key reaches the Subsonic API only, never
/// `/mornye/v1`, uploads or the WebSocket. `true` gives app keys the access
/// they had before permissions, limited by their permission set.
pub(crate) const SUBSONIC_APPS_REACH_MORNYE_API: bool = false;

/// `permission` in a refusal for an op that is not listed (it needs every
/// permission), for one that any of several allow, or for a device no
/// longer paired.
pub(crate) const ALL: &str = "all";
/// `permission` in a refusal for a Subsonic app key outside the Subsonic API.
pub(crate) const MORNYE_API: &str = "mornye_api";
/// The client feature a `hello` names to receive `permissions` and
/// `refused` messages, and the host feature that says it enforces them.
pub const FEATURE: &str = "permissions";

/// One thing the owner allows a device to do here.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Permission {
    /// See and control the player: state, commands, the queue, Play on this
    /// device, Play together.
    Player,
    /// Browse and search the Library: songs, covers, lyrics.
    Catalog,
    /// Play and download the Library's songs.
    Stream,
    /// Copy songs between the devices, show the device's songs here, ask
    /// this host to download or open a link.
    Transfers,
    /// Sync playlists, loved songs and history.
    Collections,
    /// Sync the profile, sound and app settings.
    Settings,
    /// Change or delete files here.
    Files,
    /// A phone's own choice that other phones may control or move its music
    /// through the host; no op needs it here.
    Relay,
}

impl Permission {
    pub const ALL: [Self; 8] = [
        Self::Player,
        Self::Catalog,
        Self::Stream,
        Self::Transfers,
        Self::Collections,
        Self::Settings,
        Self::Files,
        Self::Relay,
    ];

    /// The wire name.
    pub fn name(self) -> &'static str {
        match self {
            Self::Player => "player",
            Self::Catalog => "catalog",
            Self::Stream => "stream",
            Self::Transfers => "transfers",
            Self::Collections => "collections",
            Self::Settings => "settings",
            Self::Files => "files",
            Self::Relay => "relay",
        }
    }

    pub fn from_name(name: &str) -> Option<Self> {
        Self::ALL
            .into_iter()
            .find(|permission| permission.name() == name)
    }

    /// The permissions this one needs as well: songs are streamed, copied,
    /// collected and changed by their Library ids.
    pub fn requires(self) -> &'static [Self] {
        match self {
            Self::Stream | Self::Collections | Self::Files => &[Self::Catalog],
            Self::Transfers => &[Self::Catalog, Self::Stream],
            Self::Relay => &[Self::Player],
            Self::Player | Self::Catalog | Self::Settings => &[],
        }
    }

    fn bit(self) -> u8 {
        1 << self as u8
    }
}

/// A set of [`Permission`]s.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct Permissions(u8);

impl Permissions {
    pub const NONE: Self = Self(0);
    pub const ALL: Self = Self(0b1111_1111);

    pub fn contains(self, permission: Permission) -> bool {
        self.0 & permission.bit() != 0
    }

    #[must_use]
    pub fn with(self, permission: Permission) -> Self {
        Self(self.0 | permission.bit())
    }

    #[must_use]
    pub fn without(self, permission: Permission) -> Self {
        Self(self.0 & !permission.bit())
    }

    /// The permissions whose requirements are granted too.
    #[must_use]
    pub fn effective(self) -> Self {
        let mut effective = self;
        loop {
            let next = Permission::ALL
                .into_iter()
                .fold(effective, |set, permission| {
                    if permission
                        .requires()
                        .iter()
                        .all(|required| set.contains(*required))
                    {
                        set
                    } else {
                        set.without(permission)
                    }
                });
            if next == effective {
                return effective;
            }
            effective = next;
        }
    }

    /// Wire names in [`Permission::ALL`] order.
    pub fn names(self) -> Vec<&'static str> {
        Permission::ALL
            .into_iter()
            .filter(|permission| self.contains(*permission))
            .map(Permission::name)
            .collect()
    }

    /// The known names among `names`; others are skipped.
    pub fn from_names<'a>(names: impl IntoIterator<Item = &'a str>) -> Self {
        names
            .into_iter()
            .filter_map(Permission::from_name)
            .fold(Self::NONE, Self::with)
    }
}

/// Where a request arrives.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum Surface {
    /// `/rest`.
    Subsonic,
    /// `/mornye/v1`, uploads and the WebSocket.
    Mornye,
}

/// What a request needs.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum Need {
    Nothing,
    One(Permission),
    /// Either of these.
    Any(&'static [Permission]),
    /// Names not listed in this module: only a device with
    /// [`Grant::Everything`].
    Everything,
}

/// What a device may do: everything, permissions added later included, or
/// the set the owner narrowed it to.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum Grant {
    Everything,
    /// The owner's choices; each counts once what it needs is chosen too.
    Only(Permissions),
}

impl Grant {
    /// The permissions in force.
    pub(crate) fn permissions(self) -> Permissions {
        match self {
            Self::Everything => Permissions::ALL,
            Self::Only(chosen) => chosen.effective(),
        }
    }

    /// The owner's choices, also those waiting for what they need.
    pub(crate) fn chosen(self) -> Permissions {
        match self {
            Self::Everything => Permissions::ALL,
            Self::Only(chosen) => chosen,
        }
    }

    /// Whether `need` is met; else the permission a refusal names.
    pub(crate) fn allows(self, need: Need) -> Result<(), Refusal> {
        let granted = self.permissions();
        match need {
            Need::Nothing => Ok(()),
            Need::One(permission) if granted.contains(permission) => Ok(()),
            Need::One(permission) => Err(Refusal::of(permission.name())),
            Need::Any(any) if any.iter().any(|permission| granted.contains(*permission)) => Ok(()),
            // Which of them the device meant is not known here.
            Need::Any(_) => Err(Refusal::of(ALL)),
            Need::Everything if self == Self::Everything => Ok(()),
            Need::Everything => Err(Refusal::of(ALL)),
        }
    }
}

/// A refused request: the permission it needed and a message for logs.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) struct Refusal {
    pub(crate) permission: &'static str,
    pub(crate) message: String,
}

impl Refusal {
    pub(crate) fn of(permission: &'static str) -> Self {
        Self {
            permission,
            message: format!("This device is not allowed {permission} here"),
        }
    }

    /// The `/mornye/v1` reply: 403 `{"error":"forbidden","permission","message"}`.
    pub(crate) fn body(&self) -> Value {
        json!({
            "error": "forbidden",
            "permission": self.permission,
            "message": self.message,
        })
    }
}

/// Whether `record` may do what `need` names on `surface`.
pub(crate) fn check(record: &DeviceRecord, surface: Surface, need: Need) -> Result<(), Refusal> {
    if surface == Surface::Mornye && record.is_subsonic_app() && !SUBSONIC_APPS_REACH_MORNYE_API {
        return Err(Refusal {
            permission: MORNYE_API,
            message: "Subsonic apps reach the Subsonic API only".to_owned(),
        });
    }
    record.grant().allows(need)
}

// The tables. A new op, method or message type goes in one of them, or it
// needs every permission. `test/link_permissions_test.dart` checks that
// every op the app registers is in `OPS`.

const PLAYER: Need = Need::One(Permission::Player);
const CATALOG: Need = Need::One(Permission::Catalog);
const STREAM: Need = Need::One(Permission::Stream);
const TRANSFERS: Need = Need::One(Permission::Transfers);
const COLLECTIONS: Need = Need::One(Permission::Collections);
const SETTINGS: Need = Need::One(Permission::Settings);
const FILES: Need = Need::One(Permission::Files);

/// Subsonic methods. Others answer "not implemented" and need nothing.
const SUBSONIC: &[(&str, Need)] = &[
    ("ping", Need::Nothing),
    ("getLicense", Need::Nothing),
    ("getOpenSubsonicExtensions", Need::Nothing),
    ("getMusicFolders", Need::Nothing),
    ("getUser", Need::Nothing),
    ("getIndexes", CATALOG),
    ("getArtists", CATALOG),
    ("getArtist", CATALOG),
    ("getAlbum", CATALOG),
    ("getSong", CATALOG),
    ("getLyricsBySongId", CATALOG),
    ("getMusicDirectory", CATALOG),
    ("getAlbumList", CATALOG),
    ("getAlbumList2", CATALOG),
    ("getRandomSongs", CATALOG),
    ("getGenres", CATALOG),
    ("getSongsByGenre", CATALOG),
    ("search2", CATALOG),
    ("search3", CATALOG),
    ("getCoverArt", CATALOG),
    ("stream", STREAM),
    ("download", STREAM),
    ("getPlaylists", COLLECTIONS),
    ("getPlaylist", COLLECTIONS),
    ("createPlaylist", COLLECTIONS),
    ("updatePlaylist", COLLECTIONS),
    ("deletePlaylist", COLLECTIONS),
    ("star", COLLECTIONS),
    ("unstar", COLLECTIONS),
    ("getStarred", COLLECTIONS),
    ("getStarred2", COLLECTIONS),
    ("scrobble", COLLECTIONS),
    ("getPlayQueue", PLAYER),
    ("savePlayQueue", PLAYER),
];

/// Forwarded `/mornye/v1/<op>`s.
const OPS: &[(&str, Need)] = &[
    ("state", PLAYER),
    ("player/details", PLAYER),
    ("command", PLAYER),
    ("handoff/play", PLAYER),
    ("handoff/append", PLAYER),
    ("handoff/current", PLAYER),
    ("queue/add", PLAYER),
    ("devices", PLAYER),
    ("transfer", PLAYER),
    ("together/time", PLAYER),
    ("together/start", PLAYER),
    ("together/align", PLAYER),
    ("together/stop", PLAYER),
    ("subsonic/getPlayQueue", PLAYER),
    ("subsonic/savePlayQueue", PLAYER),
    ("resolve", CATALOG),
    ("downloads", TRANSFERS),
    ("open", TRANSFERS),
    ("transfers/offer", TRANSFERS),
    ("phone/catalog", TRANSFERS),
    ("phone/covers", TRANSFERS),
    ("collections", COLLECTIONS),
    ("history", COLLECTIONS),
    ("history/artwork", COLLECTIONS),
    ("subsonic/getPlaylists", COLLECTIONS),
    ("subsonic/getPlaylist", COLLECTIONS),
    ("subsonic/createPlaylist", COLLECTIONS),
    ("subsonic/updatePlaylist", COLLECTIONS),
    ("subsonic/deletePlaylist", COLLECTIONS),
    ("subsonic/star", COLLECTIONS),
    ("subsonic/unstar", COLLECTIONS),
    ("subsonic/getStarred", COLLECTIONS),
    ("subsonic/scrobble", COLLECTIONS),
    ("preferences", SETTINGS),
    ("preferences/profile", SETTINGS),
    ("preferences/app", SETTINGS),
    ("library/jobs", FILES),
];

/// WebSocket messages from the device. Its own player, what it can do and
/// its answers to this host's requests and commands, refusals included,
/// need nothing (a transfer the device starts is checked at
/// `transfers/offer`).
const MESSAGES: &[(&str, Need)] = &[
    ("player.state", Need::Nothing),
    ("client.features", Need::Nothing),
    ("command.result", Need::Nothing),
    ("files.sending", Need::Nothing),
    // The phone is still getting a song asked for ready (contract 13.10).
    ("files.preparing", Need::Nothing),
    ("files.failed", Need::Nothing),
    ("files.lyrics", Need::Nothing),
    ("files.deleted", Need::Nothing),
    ("transfers.status", Need::Nothing),
    ("transfers.cancel", Need::Nothing),
    ("refused", Need::Nothing),
    ("together.state", PLAYER),
    ("together.action", PLAYER),
    ("lyrics.translation", CATALOG),
    ("lyrics.translation.request", CATALOG),
    ("downloads.subscribe", TRANSFERS),
    ("collections.changed", COLLECTIONS),
    ("preferences.changed", SETTINGS),
];

/// Pushes to the device. This host's own requests and actions toward the
/// device need nothing here: the device decides.
const PUSHES: &[(&str, Need)] = &[
    ("welcome", Need::Nothing),
    ("permissions", Need::Nothing),
    ("refused", Need::Nothing),
    ("command", Need::Nothing),
    ("open", Need::Nothing),
    ("files.request", Need::Nothing),
    ("files.lyrics.request", Need::Nothing),
    ("files.delete.request", Need::Nothing),
    ("transfers.offer", Need::Nothing),
    ("transfers.status", Need::Nothing),
    ("transfers.cancel", Need::Nothing),
    ("lyrics.translation.request", Need::Nothing),
    ("player.state", PLAYER),
    ("together.state", PLAYER),
    ("together.action", PLAYER),
    ("devices", PLAYER),
    ("catalog.changed", CATALOG),
    ("lyrics.translation", CATALOG),
    ("downloads.changed", TRANSFERS),
    ("downloads.delta", TRANSFERS),
    ("collections.changed", COLLECTIONS),
    ("preferences.changed", SETTINGS),
    // Only to the device whose job it is: it also hears that a job stopped
    // because it lost `files`.
    ("library.job", Need::Nothing),
];

fn lookup(table: &[(&str, Need)], name: &str, unlisted: Need) -> Need {
    table
        .iter()
        .find(|(listed, _)| *listed == name)
        .map_or(unlisted, |(_, need)| *need)
}

/// What the Subsonic method `method` needs.
pub(crate) fn for_subsonic(method: &str) -> Need {
    lookup(SUBSONIC, method, Need::Nothing)
}

/// What the forwarded `/mornye/v1/<op>` needs.
pub(crate) fn for_op(op: &str) -> Need {
    lookup(OPS, op, Need::Everything)
}

/// What `op` needs when its method decides, so a refusal comes before the
/// body is read; `None` when the body decides ([`for_body`]). A device may
/// always read its own file jobs, which show it nothing else.
pub(crate) fn for_method(op: &str, post: bool) -> Option<Need> {
    match op {
        "library/jobs" if post => None,
        "library/jobs" => Some(Need::Nothing),
        _ => Some(for_op(op)),
    }
}

/// What a `POST` of `op` with the JSON `args` needs, where [`for_method`]
/// left it to the body: a device may always cancel its own file jobs.
pub(crate) fn for_body(op: &str, args: &Map<String, Value>) -> Need {
    if op == "library/jobs" && args.get("cancel") == Some(&Value::Bool(true)) {
        return Need::Nothing;
    }
    for_op(op)
}

/// `PUT /mornye/v1/files/<name>`: songs sent for Play on this device, or
/// copied here. Also its resumable forms (contract 13.10).
const UPLOAD: Need = Need::Any(&[Permission::Player, Permission::Transfers]);

/// What an upload needs. A device names its `purpose` (`?for=player` or
/// `?for=transfers`), so a refusal names what the person was doing; an
/// upload without one, such as an older phone's, needs either.
pub(crate) fn for_upload(purpose: Option<&str>) -> Need {
    match purpose.and_then(Permission::from_name) {
        Some(permission @ (Permission::Player | Permission::Transfers)) => Need::One(permission),
        _ => UPLOAD,
    }
}

/// What a WebSocket message of `kind` from the device needs.
pub(crate) fn for_message(kind: &str) -> Need {
    lookup(MESSAGES, kind, Need::Everything)
}

/// What a push of `kind` to the device needs.
pub(crate) fn for_push(kind: &str) -> Need {
    lookup(PUSHES, kind, Need::Everything)
}

/// The `type` of a JSON message.
pub(crate) fn kind(message: &Value) -> &str {
    message.get("type").and_then(Value::as_str).unwrap_or("")
}

/// Puts [`ALL`] in place of a `permission` this version does not know in a
/// device's frame, such as its `refused`, so the app hears known names only.
pub(crate) fn tidy(message: &mut Value) {
    if let Some(permission) = message.get_mut("permission")
        && !permission
            .as_str()
            .is_some_and(|name| name == ALL || Permission::from_name(name).is_some())
    {
        *permission = Value::from(ALL);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn record(platform: &str, permissions: Option<Permissions>) -> DeviceRecord {
        DeviceRecord {
            device_id: "device".to_owned(),
            name: "Device".to_owned(),
            platform: platform.to_owned(),
            api_key: "key".to_owned(),
            paired_ms: 0,
            last_seen_ms: None,
            permissions: permissions
                .map(|set| set.names().into_iter().map(str::to_owned).collect()),
        }
    }

    #[test]
    fn names_round_trip_and_unknown_names_are_skipped() {
        for permission in Permission::ALL {
            assert_eq!(Permission::from_name(permission.name()), Some(permission));
        }
        assert_eq!(Permission::from_name("everything"), None);
        let set = Permissions::from_names(["player", "stream", "later"]);
        assert_eq!(set.names(), vec!["player", "stream"]);
        assert_eq!(
            Permissions::from_names(Permissions::ALL.names()),
            Permissions::ALL
        );
    }

    #[test]
    fn a_permission_counts_only_with_what_it_needs() {
        let set = Permissions::NONE
            .with(Permission::Stream)
            .with(Permission::Transfers)
            .with(Permission::Files)
            .with(Permission::Player);
        assert_eq!(set.effective().names(), vec!["player"]);
        let catalog = Permissions::NONE.with(Permission::Catalog);
        assert_eq!(
            catalog.with(Permission::Transfers).effective().names(),
            vec!["catalog"],
            "copying also needs streaming"
        );
        assert_eq!(
            catalog
                .with(Permission::Stream)
                .with(Permission::Transfers)
                .effective()
                .names(),
            vec!["catalog", "stream", "transfers"]
        );
        assert_eq!(Permissions::ALL.effective(), Permissions::ALL);
        for permission in Permission::ALL {
            for required in permission.requires() {
                assert!(
                    !Permissions::ALL
                        .without(*required)
                        .effective()
                        .contains(permission)
                );
            }
        }
    }

    #[test]
    fn checks_follow_the_record() {
        let player = Permissions::NONE.with(Permission::Player);
        let phone = record("android", Some(player));
        assert_eq!(check(&phone, Surface::Mornye, for_op("command")), Ok(()));
        let refused = check(&phone, Surface::Mornye, for_op("collections")).unwrap_err();
        assert_eq!(refused.permission, "collections");
        assert_eq!(refused.body()["error"], "forbidden");
        assert_eq!(refused.body()["permission"], "collections");
        assert_eq!(
            check(&phone, Surface::Mornye, for_op("later/op"))
                .unwrap_err()
                .permission,
            ALL
        );
        assert_eq!(check(&phone, Surface::Mornye, for_upload(None)), Ok(()));
        assert_eq!(
            check(&phone, Surface::Mornye, for_upload(Some("player"))),
            Ok(())
        );
        assert_eq!(
            check(&phone, Surface::Mornye, for_upload(Some("transfers")))
                .unwrap_err()
                .permission,
            "transfers"
        );
        // Without a purpose the host cannot tell playing from copying.
        let nothing = record("ios", Some(Permissions::NONE));
        for (purpose, named) in [
            (None, ALL),
            (Some("player"), "player"),
            (Some("transfers"), "transfers"),
            (Some("files"), ALL),
        ] {
            assert_eq!(
                check(&nothing, Surface::Mornye, for_upload(purpose))
                    .unwrap_err()
                    .permission,
                named,
                "{purpose:?}"
            );
        }
        assert_eq!(
            check(&phone, Surface::Subsonic, for_subsonic("stream"))
                .unwrap_err()
                .permission,
            "stream"
        );
        assert_eq!(
            check(&phone, Surface::Subsonic, for_subsonic("ping")),
            Ok(())
        );

        // A device recorded as having everything also reaches ops listed
        // later; one narrowed to every permission known today does not.
        let everything = record("android", None);
        assert_eq!(
            check(&everything, Surface::Mornye, for_op("later/op")),
            Ok(())
        );
        assert_eq!(
            check(&everything, Surface::Subsonic, for_subsonic("download")),
            Ok(())
        );
        let listed = record("android", Some(Permissions::ALL));
        assert_eq!(listed.grant().permissions(), Permissions::ALL);
        assert_eq!(
            check(&listed, Surface::Mornye, for_op("later/op"))
                .unwrap_err()
                .permission,
            ALL
        );
    }

    #[test]
    fn a_device_may_always_cancel_its_own_file_jobs() {
        let phone = record("android", Some(Permissions::NONE));
        let args = |value: Value| value.as_object().unwrap().clone();
        assert_eq!(for_method("library/jobs", true), None);
        assert_eq!(
            check(
                &phone,
                Surface::Mornye,
                for_body(
                    "library/jobs",
                    &args(json!({"id": "job-1", "cancel": true}))
                )
            ),
            Ok(())
        );
        for body in [
            json!({"id": "job-1", "action": "deleteFiles"}),
            json!({"id": "job-1", "cancel": "true"}),
            json!({}),
        ] {
            assert_eq!(
                check(
                    &phone,
                    Surface::Mornye,
                    for_body("library/jobs", &args(body))
                )
                .unwrap_err()
                .permission,
                "files"
            );
        }
        assert_eq!(
            for_body("collections", &args(json!({"cancel": true}))),
            Need::One(Permission::Collections)
        );
    }

    #[test]
    fn the_method_decides_before_the_body_where_it_can() {
        // Its own jobs, also those stopped for want of `files`.
        assert_eq!(for_method("library/jobs", false), Some(Need::Nothing));
        assert_eq!(for_push("library.job"), Need::Nothing);
        for post in [false, true] {
            assert_eq!(for_method("collections", post), Some(COLLECTIONS));
            assert_eq!(for_method("later/op", post), Some(Need::Everything));
        }
    }

    #[test]
    fn frames_name_only_known_permissions() {
        for (sent, kept) in [
            (json!("player"), json!("player")),
            (json!(ALL), json!(ALL)),
            (json!("anything at all"), json!(ALL)),
            (json!(7), json!(ALL)),
        ] {
            let mut message = json!({"type": "refused", "permission": sent});
            tidy(&mut message);
            assert_eq!(message["permission"], kept);
        }
        let mut plain = json!({"type": "player.state"});
        tidy(&mut plain);
        assert_eq!(plain, json!({"type": "player.state"}));
    }

    #[test]
    fn subsonic_apps_reach_only_the_subsonic_api() {
        let app = record("subsonic", None);
        assert_eq!(
            check(&app, Surface::Subsonic, for_subsonic("stream")),
            Ok(())
        );
        assert_eq!(check(&app, Surface::Subsonic, for_subsonic("star")), Ok(()));
        assert_eq!(
            check(&app, Surface::Mornye, for_op("command")).map_err(|refusal| refusal.permission),
            if SUBSONIC_APPS_REACH_MORNYE_API {
                Ok(())
            } else {
                Err(MORNYE_API)
            }
        );
    }

    #[test]
    fn tables_list_each_name_once_and_never_everything() {
        for table in [SUBSONIC, OPS, MESSAGES, PUSHES] {
            let mut seen = std::collections::HashSet::new();
            for (name, need) in table {
                assert!(seen.insert(*name), "{name} is listed twice");
                assert_ne!(*need, Need::Everything, "{name}");
            }
        }
        assert_eq!(for_op("library/jobs"), FILES);
        assert_eq!(for_op("later/op"), Need::Everything);
        assert_eq!(for_message("later.message"), Need::Everything);
        assert_eq!(for_push("later.push"), Need::Everything);
        assert_eq!(for_subsonic("getLaterThing"), Need::Nothing);
    }
}

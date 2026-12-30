# Changelog

Notes for the people who use the app: what was added, what works better and
what was fixed. A release puts the section named after its version (or
`Unreleased`) at the top of its notes, in the app's update dialog and in the
Telegram post, with the full commit list folded under it. Write list items
only, since the update dialog shows nothing else, and put what matters most
first: the dialog stops at 2000 characters in versions before 5.4.5 and at
8096 from 5.4.5 on, and the Telegram post at 2500. GitHub shows it whole.

Versions 4.9.7 to 5.4.0 have their notes on the
[releases page](https://github.com/mornyeapp/Mornye/releases).

## [5.6.2] - Unreleased

### Added

- **Mix the song yourself**: *Vocals and instruments* in the menu beside the lyrics sets how loud the singer, the drums, the bass and the rest play, on fast phones, tablets and computers, after a download of about 80 MB. The sliders run sideways, or up and down if you choose so in its settings. iPhone, iPad and Mac can turn the singer or the music down without it (iOS 18 or macOS 15 and later).
- **Put your own player together**: In the Material style, *Player design* in the player's menu offers twelve ready players for phones, tablets and computers, such as a turntable, a cassette, a clear record on a rainy window or half a page that leaves the app in use.
- **Change every part of it**: Choose the cover, the timeline, the buttons, the title and the colors, then drag any part anywhere, make it larger or turn it. The text follows the size set on your device.
- **A timeline of any shape**: The timeline can go around the record, run half around it, follow the edge of the cover or stand upright, and you can still drag it to seek.
- **Your own pictures on the player**: Add a picture as the background, on the record or as a sticker, and write a few words of your own. Backups keep your pictures too.
- **Put your own lock screen together**: In the Material style, the lock screen player on Android and the idle screen on computers now come in eleven looks, such as a record right under the time, a flip clock with a cassette or your own picture behind a thin clock, and you can change every part of them. Hold the lock screen, or open *Look* in its settings.
- **Share the player or the lock screen you made**: Save it as a file with its pictures and your name, send it to a friend, and they use it right after opening the file. Where a photo was taken is never in it.
- **Lyrics word by word**: For lyrics that only light up whole lines, Mornye can now listen to the song on your device and find when each word is sung; choose *Word by word* in the lyrics menu, which downloads the song's language once (about 30 to 40 MB).
- **Widgets and lock screen in the Cupertino style**: The widgets, the lock screen player on Android and the idle screen on computers now have a look of their own in the Cupertino style; the widgets have one *Play* or *Pause* button, and larger ones a list you can play from.
- **Your own accent color**: In the Material style, turn off *Dynamic Color* in *Settings > Appearance* and pick any color with a slider or by its code, such as #1DB954 or 29, 185, 84; black and white is there too.
- **Four palettes**: *Calm*, *Vibrant*, *Expressive* and *Faithful* decide how the colors of the whole app grow out of your accent color, from soft shades to as close to it as possible.
- **Choose your animations**: Mornye leaves out some animations on slower devices. In *Settings > Appearance*, *Animations* can now turn on all of them anyway, or only the parts you pick, such as the player or the lyrics.
- **Stereo Dolby on a USB DAC**: With *USB DAC* as the output on Android 14 or later, stereo AC-4 and E-AC-3 songs now reach the DAC without the system's resampling, if your phone can decode them.
- **Date added and date modified**: The Library can now sort songs and albums by either date, and songs you add from now on keep the day they came in after a rescan or a change to their tags.
- **Love several songs at once**: Pick songs in the Library, an album or a playlist and choose *Add to Loved* in the bar or the right-click menu.
- **Queued songs play first**: Turn it on under *Queue* in the playback settings, and *Add to queue* plays songs right after the current one, in the order you add them, before the rest of the list.
- **Every song equally loud, without clipping**: Turn on *Automatic pre-amp* under *Volume normalization*, and the quietest song in your Library sets how far all the others are turned down.
- **Loved in the sidebar**: On computers, and on tablets in the Cupertino style, *Loved* now has a row of its own beside your playlists.
- **Take a song out of your statistics**: Right-click or hold a song in *Listening statistics* and choose *Remove from statistics* to delete its time in the days shown.
- **Pause when the computer sleeps**: Turn it on under *Automatic playback* in the settings, and a song no longer plays on when your computer wakes up.
- **UPC in folder and file names**: *Custom Folder Structure* and the filename formats now have a *{upc}* tag for the barcode of the release, which keeps a deluxe edition and the standard one apart.

### Improved

- **See the lyrics before they are saved**: *Find lyrics* and *Search online* now show the words first, so you can play the song to check the timing or choose another result; nothing goes into the file until you press *Save lyrics*. For several songs you get a list to look through.
- **The Mornye style is now called Cupertino**: Mornye is the name of the app, so the style beside *Material* in *Settings > Appearance* has a name of its own; your choice stays as it is.
- **Previous, play and next on every wide widget**: On Android, the player widget four cells wide and one cell high now has all three buttons in *Covers*, *Detailed* and *Classic*, on phones with small cells too, and covers on larger *Detailed* and *Classic* widgets are sharper.
- **Songs in the Cupertino style**: On phones and tablets, *Songs* in the Library is now a calm list with sorting and filters in menus and letters down the side to jump; hold a song to lift it and see what you can do with it.
- **Picking several songs in the Cupertino style**: The bars themselves now turn into the actions, with a bin beside them, and computers get one slim line instead of a panel.
- **New artist pages in the Cupertino style**: On phones, tablets and computers, *Artists* in the Library lists every artist by letter with your favorites first, and an artist opens as a full page with their picture, newest album, most played songs and albums.
- **Listening statistics in the Cupertino style**: The page is now one chart that shows which artists filled each day; pick a day or an artist to see its time and songs, or drag sideways for the days before.
- **Identify Song in the Cupertino style**: The microphone in *Search* now opens a small sheet, or a panel under the button on tablets and computers. Bars follow the music, then the song's cover takes their place with *Play* or *Search* under it.
- **Songs identified sooner**: In both styles, *Identify Song* now looks for the song after three seconds of music, then again after five.
- **The Cupertino style answers your finger**: On phones and tablets, the timeline and the volume bar swell while you hold them and stretch like rubber past the end, rows and covers light up or dim the moment you touch them, play, pause and the star bounce as they change, and the cover springs forward when the music starts. The bars, switches, tabs and the star give a light tick.
- **A tidier Cupertino style**: On phones and tablets, every page of the Cupertino style now shares the same edges, round buttons, faint arrows and line icons. The title stays in the middle of the bar as you scroll, empty and error pages look alike, the choices on a sheet stand out from it, and *Storage & Cache*, *Local Library* and *About* follow the other settings.
- **Song details and the tag editor in the Cupertino style**: On phones and tablets, a song's facts now stand in groups with each value at the end of its row, the page no longer shines through the tag editor, notes in Settings are quiet text instead of pink cards, and *Appearance*, *Download*, *Logs*, *Donate* and the lists you put in order follow the other settings. In those lists a swipe now scrolls; hold a row or its handle to move it.
- **White labels on buttons in the Cupertino style**: In dark mode, words and symbols on blue, purple, pink and red buttons are now white instead of black.
- **A soft blur behind every top bar**: In both styles, on phones, tablets and computers, what you scroll now blurs behind the title and the buttons instead of ending at a solid bar. Where a device leaves the blur out, *Always use blur effects* in *Settings > Appearance* turns it on.
- **Smoother glass in the Cupertino style**: On phones, words behind the tab bar and the mini player now fade into a soft blur instead of a fine pattern of repeated letters.
- **The timeline and volume bar in the Cupertino style**: On phones and tablets, dragging moves the song or the volume from where it is, wherever on the bar you start, so a stray touch no longer jumps to another part or turns the music up; a quick tap still jumps there.
- **The Cupertino style on tablets**: The tabs now stand at the top of the page, and a button turns them into a sidebar with your pins, Library, playlists and profile. Covers are larger, while bars and buttons no longer take more room than they need.
- **The player on tablets**: In the Cupertino style, the mini player now also has shuffle, repeat, lyrics, *Up next* and the menu of the song. With the tablet on its side, the full player shows a large cover beside the lyrics or the queue, with its buttons in the corners of the screen, and lyrics are larger to read from further away.
- **The cover stays beside the lyrics**: In the Material style, on a tablet on its side or an open foldable, the cover now moves over the title and the buttons when you open the lyrics, instead of going away.
- **Settings on tablets**: In the Cupertino style, the list of subjects now stays beside the page you open.
- **Albums and playlists on tablets**: In the Cupertino style, the title and the buttons stand beside the cover, so the songs start higher on the page.
- **Lyrics a step ahead**: In both styles, the next line of lyrics timed word by word now moves up just before it is sung instead of with its first word, and the lines below follow one after another.
- **A shorter sort menu**: The Library's sort menu now names each order once; choose it again to turn it around.
- **Dolby surround beside a USB DAC**: On Android, Dolby songs with more than two channels now go straight to the playback engine with spatial audio while a DAC or the hi-res player is set as the output.
- **Less battery with a DAC**: On Android, the *Hi-Res*, *USB DAC* and *USB DAC, direct* outputs now wake the processor up to eight times less often while a song plays.
- **Lighter custom players and mixer**: Shadows, glowing digits, blurred backgrounds and the marks in the mixer are now drawn once instead of on every frame while a song plays.
- **Smoother tiles in Search on computers**: The blurred covers of the *Browse* tiles no longer blur again on every frame while you scroll.
- **A much smaller Library database**: In a test with 5,400 songs it went from 175 MB to 21 MB. The first start after the update tidies it once, which takes about a second.
- **Leftover download parts removed**: Parts of downloads that were cut off when the app closed no longer stay on your storage.
- **Mornye Link uses less battery**: While your computer is off or you are away from home, the phone looks for it only now and then, and it sends its song list at most once a minute while downloads finish.
- **Loved, Wishlist and playlists**: marking many songs is quicker, and the buttons of the selection bar no longer come and go with each mark.
- **Playlist files in music folders**: Your folders are searched for them only after a scan, not at every change in the Library, and an open one no longer jumps meanwhile.
- **Link**: The song list of a phone reaches the computer without waiting for its web covers.

### Fixed

- **Very large covers stay sharp in FLAC**: Covers up to 16.7 MB, the most a FLAC file can hold, are now saved untouched, and a larger one is saved in the best quality that fits instead of shrinking to a few MB.
- **USB DAC, direct plays again**: On some phones since 5.6.0, *USB DAC, direct* paused every song after a second and said that the USB audio route changed. Mornye now finds by itself how much sound your phone and DAC take ahead of time, and picks the song up again if the DAC stops taking it.
- **The song plays on while its lyrics are saved**: On Android, saving lyrics found for the song that is playing could stop it. They now show at once and go into the file when the song ends.
- **Edit the song that is playing**: On Android, saving its details, cover or volume level could make it jump or stop. It now plays on.
- **USB DAC on phones without the mode for it**: If Android on your phone has no bit-perfect mode for your DAC, *USB DAC* now says so and names the output that works without it.
- **Listening time while the computer sleeps**: Hours of sleep or hibernation with a song open no longer count as listening.
- **Artists on Android 13 and older**: The albums of an artist in the Library open again when *Artist grouping* also counts the artists of single songs.
- **Loved songs that lost their mark**: A song now stays loved after its file moves or its tags change, and a song you loved in *Search* is also loved in your Library.
- **Songs without ReplayGain tags**: With *Volume normalization* on, these songs and songs from your network now follow the pre-amp too, instead of playing louder than the rest.
- **Lossy songs saved as FLAC**: *Hi-Res Authenticity* now also recognizes songs that were Opus once, such as those from YouTube, and MP3 or AAC songs whose sample rate was changed, and says so when it cannot tell.
- **Widgets on a new song**: The player widget no longer flashes a note before the cover of the next song appears.
- **App icon with Mornye Link**: On Android, a new app icon now also appears while the phone is paired with a computer or shares its music, and Link stays connected.
- **A line on the lock screen player**: No dark line shows across the clock or the cover any more while you open and close the lyrics.
- **Lock screen player after an update**: When the app was updated while its player was on the lock screen, the player now shows again on the next lock.
- **Lyrics after a start from headphones**: On Android, a song you start from your headphones or the car while Mornye is closed now shows the lyrics from the *.lrc* file beside it.
- **Lyrics that lit up too early**: In the Cupertino style, the next line of lyrics timed word by word no longer flashes for a moment as it moves up, most of all in fast songs.
- **The title on its way to the queue**: In the Material style on phones, the title and artist no longer darken for a moment while you open and close *Up next* in the player.
- **The artist on the way to the player**: In the Material style on phones, the artist no longer fades out and back in while the player opens from the mini player or closes into it, and the title's letters change smoothly.
- **Joined buttons on a TV**: On Android TV, the remote now moves on from rows of joined buttons such as *System*, *Light* and *Dark* instead of getting stuck there.
- **Covers on Discord sooner**: *Discord Rich Presence* now shows a song's cover as soon as it is found, most often together with the title, instead of up to 15 seconds later.
- **The quality label in the middle**: In the player, a label such as *Lossless* stands in the middle between the two times again.
- **Drag handles that always answer**: In every list you can put in order, dragging from the edge of the handle now moves the row instead of scrolling the page.
- **Lyrics follow the text size**: When you change the text size of your device, open lyrics now change with it at once.
- **Headings in the Cupertino style**: On Android, Windows and Linux, the letters of larger headings no longer stand too far apart.
- **Albums without a name**: The Library calls them *Unknown Album* now instead of leaving the title empty.
- **Signal path in the audio information**: While a song goes to a USB DAC past Android's mixer, the page no longer says *System mixer*.
- **Italian sort menu**: *Release date*, newest and oldest, no longer have each other's names.
- **Songs that do not say their length**: On Android, moving the timeline of such a song with the *Hi-Res* or *USB DAC, direct* output no longer sends it back to the start.
- **Canceling a scan at once**: On Android, *Cancel* right after a scan of a slow folder begins now stops it instead of being forgotten.
- **Songs opened from other apps no longer pile up**: On Android, Mornye keeps a copy of each song you open from another app; copies older than two weeks that no queue, playlist or *Loved* needs are now deleted.
- **A title that stayed dim**: In the Cupertino style, tapping the title in the player no longer leaves it dimmed when there is no album or artist to open, as with radio.
- **Songs cut short on a full SD card**: Writing tags or a download into a folder you chose now checks the free space first and writes again after an error, so the song is not left incomplete.
- **Downloads that finish together**: A download that fails at the last step no longer leaves a song in your folder that the Library then lists as finished, and album ReplayGain waits for a song that is just starting.
- **Podcast downloads and the queue after an update on iPhone**: Updating the app no longer makes it forget downloaded episodes or the songs of the last queue.
- **Podcasts that came back**: A show you stop following while it refreshes now stays away.
- **Autoplay follows your changing taste**: What you liked long ago now counts less with time, also when you listen every day.
- **Casting podcasts**: Episodes whose link does not name a file type can now be cast.
- **Playlists**: an open playlist keeps its songs on show while Mornye Link syncs, instead of going back to its placeholder.
- **Artists from extensions**: the page no longer loads twice, shows the artist's releases and can be opened offline again.
- **Online albums**: the moving cover and the quality marks stay when you open the same album again.
- **Extension store**: installing an extension from a file updates the store and the update badge at once.
- **Tags**: editing an MP3 or AIFF, or writing its loudness, keeps the fields Mornye does not show, such as tempo, key and gapless data.
- **Tags**: comments no longer show technical iTunes values, and older M4A files show their genre.
- **Lyrics**: a live or longer version no longer takes the timing of the studio version from LRCLIB.
- **Library**: a folder that may not be opened no longer stops the whole scan, and the recycle bin of a drive is left out.
- **CUE sheets**: a sheet beside an album with one file for each song no longer adds the songs a second time.
- **Library**: in very large libraries on computers and iPhone, two songs can no longer take each other's place.
- **Network**: search, lyrics and covers no longer wait on a dead connection after a change between Wi-Fi, mobile data and a VPN.
- **Linux**: the window keeps its size and place after the mini player was opened from a maximized window.
- **Mac**: closing the window to the menu bar while it is in full screen leaves full screen first, so no empty screen stays behind.
- **Extensions**: Cancelling one download no longer fails the others that wait for the same sign-in, and a lost connection is no longer shown as a refused extension.
- **Finding songs**: A moment without a connection is no longer remembered for up to half an hour as "not found".
- **Album artist**: A song that is also on a compilation no longer gets "Various Artists" as the artist of its own album.
- **WAV and AIFF**: Songs without a title keep their volume level and genre when they are edited.
- **Download Discography**: It now takes every release of the artist, also those you have not scrolled to, and so does selecting all.
- **Audiobooks**: A paused book stays paused when you move it into another file.
- **Albums on computers**: The Cupertino page goes on past the first 40 albums in a very large window.
- **Covers**: Playlist covers no longer blink when the Library changes, and long lists of downloads on large screens show all their covers.
- **WAV and AIFF downloads on Android**: They no longer end in ".wav.wav", and automatic conversion takes them too.

## [5.6.1] - 2026-12-28

### Added

- **A new Rewind**: Your year in music is now a number made of your covers, in the Library in December and in *Listening statistics* all year. Tap it and the number grows into a story of moving pages: your minutes rise like water, every play of your top song draws a ring around its cover, and the artists you discovered wait behind their doors. Behind each page plays one of your own songs that belongs to it, such as your top song from its chorus on, and the speaker button turns the music off. Pages go on by themselves. Tap or swipe to go faster, and hold to stop the time. The last page plays your songs, saves them as a playlist, or makes a picture to share. The last 4 weeks, 3 months and 6 months have a Rewind of their own too. It fits phones, tablets and computers, in the Material and the Mornye style.
- **A Home that moves with your music**: In the Material style on phones, tablets and computers, Home opens with one large picture of something to play: the song you stopped at, a mix, the songs you love or an album. Swipe it, or click the next one on a computer, and the pictures turn while the one *Play* button stays where it is. On tablets and computers the first songs stand beside the picture, or the next ones while it plays, and a press on one starts there. *Continue listening* and *Mixes for you* are now part of it. In *Quick play* the song that plays grows in its row with its cover, a wave and its time, and a tap pauses it. *Recently added* says beside its title which day you have scrolled to, and *Shuffle library* makes the covers jump. To arrange Home, hold the title of a section and drag it, or tap *Edit Home*: the page folds into a list with its covers and names, and opens again in the new order.
- **Your music on the lock screen**: On Android phones and tablets, Mornye can now stand in for the lock screen while a song plays, in one of three looks. *Clock* cuts large digits out of the cover, *Cover* lays the picture across the screen, moving if it has a video, and *Lyrics* sings along under the time. Swipe to skip, slide along the wave, love the song, then swipe up to unlock or down for the phone's own lock screen. On a computer the same page comes up when you leave the Mornye window alone for a few minutes. It is off by default. Turn it on in *Settings > Player > Lock screen*, or *Idle screen* on a computer. Android needs *Display over other apps* for it, and Mornye takes you there.
- **Settings you can see**: In the Material style on phones, tablets and computers, Settings is now a page of moving pictures, one for each subject, from *Appearance*, *Layout* and *Player* to *Storage*, *Accounts* and *About*. Each one shows how it is set now, with your own choices in it and covers drawn in the colors of your theme, and one line in words. Every page is short, because it holds one subject. Tap a picture and it grows into the head of its page, where it answers while you change things. The sun or moon on *Appearance* switches between light and dark, and the new colors grow out of the button. Search now brings the switches and sliders themselves, so you can change something right in the results, or tap its name to go to its page. On a tablet held sideways and on a computer the picture stays beside the options with a button for every page, and the keys 1 to 9 open the first nine. No option has been taken out, but some have moved: search finds them all.
- **A profile that says who you are**: In the Material style on phones, tablets and computers, your photo stands in the middle of one ring made of your own listening. On a phone, the card with your photo and name at the top of Settings opens it; a tablet has the card in the corner. The ring says it in words: *Night owl*, *Weekend listener*, the genre you hear most. Swipe it or tap a button and it turns from your day into your week, your last 30 days, your genres, your decades and your sound quality. Tap a part of the ring to see what is behind it. Below, six shapes fill up toward your next round number, and a tap says how much is left. Your top artists stand as a crowd you can tap, and your top songs play right there. To edit, tap the pen: the page stays, and you change the photo, its shape and your name in place. The shape travels with your backup and, with *Sync profile*, to your other device.
- **A new first start**: On phones and tablets, the welcome, the setup and the tour are now one flow of large, moving pages. On the way you allow access, choose the folder for your music, see how to find and save a song, and pick the app's color. Tap *Next* or swipe to go on, and *Skip* leaves the tour. Android TV keeps its setup.
- **A first start made for computers**: On Windows, macOS and Linux, the welcome, the setup and the tour now fill the whole window with moving pages of their own, in place of the small panel. Enter goes on, Escape goes back and the arrow keys choose. Drag the folder with your music from the desktop into the window: it joins the Library at once, and new songs are saved there. A page for the keyboard lets you try the keys that play, skip and change the volume.
- **A first Home that fills with your music**: In the Material style on phones and tablets, a Home without music now shows nine shapes, each for something you can listen to right away: a folder on the device, radio, podcasts, your computer or your server. Add a folder and its covers fill the shapes, then move to their places on Home.
- **An empty Home on computers**: In the Material style on Windows, macOS and Linux, a Home without music now shows nine places to start from, such as a folder, radio, podcasts, a playlist file or your server. Click one or choose it with the arrow keys. You can also drop the folder with your music anywhere in the window: its covers fill the shapes, then move to their places on Home.
- **A new Identify Song**: In the Material style on phones and tablets, a shape draws the beat of the music it hears and turns into the cover of the song it finds. If the music is too quiet, the page asks you to move closer. If the connection drops, the sound is kept and *Send Again* tries once more. The large button fits the song: *Play in Mornye* when it is in your Library, *Search in Mornye* when it is not. Every identified song keeps its shape, and *Recently Identified* shows them all by day.
- **Identify Song on computers**: In the Material style on a computer, a large shape moves with the music it hears and turns into the cover of the song, and the song's color fills the window. Your earlier finds stand below by day. Space listens again and Enter plays the song or searches for it; both keys are written on their buttons.
- **The player folds into its queue**: In the Material style on phones, swipe up at the bottom of the player and it folds under your finger into the first song of *Up next*. The first times you open the player, it lifts a little by itself to show you how. Every song grows as its turn comes closer, and the next one shows how long it still takes. Hold a song to move it and see when it would play, swipe it to one side to remove it or to the other to play it next, and tap *Played* for the songs before. With Autoplay on, the songs it adds follow under their own switch, and a sleep timer marks where the music stops. *Up next* is now also in the player's *More* menu, so the queue button at the top is gone.
- **New album, playlist and artist pages**: In the Material style on phones, albums, playlists, mixes and artists open with their cover across the screen and one large button in its corner: *Play* for your own music, *Download* for music online. Scroll and both shrink into the bar, so the button is always there. The song that plays turns its own row into the player, with its cover, a wave you can slide to seek, and pause. Leave the row behind and it flies down to the floating player, and back again when you return. A playlist's cover is made of its songs' covers, and the one that plays takes the large place. An artist's albums stand in a row you turn with a finger, newest first, on your own artists and on online ones.
- **Menus with a face**: In the Material style, the menu of a song, album, playlist, artist, genre, episode or station now opens with its cover, which lifts out of the row you came from and carries *Play* on its corner. The actions you use most are buttons under it, *Love* fills where it is and *Edit and convert*, *Send and share* and *Copy* gather the rest. On a phone it is a sheet at the bottom, on a tablet a card beside your finger, and on a computer a menu at the pointer whose pages open next to it. Convert, playlists and questions such as *Delete file* open inside the same menu with a way back, and Convert shows how large your files are now and about how large they get. Nothing has been taken out: every action is still there, in the player, the queue, the lyrics and the bar for selected songs too.
- **The new pages on tablets and computers**: In the Material style, on a computer and on a tablet held sideways, the cover, the title and the buttons stay beside the songs while you scroll. On an upright tablet they stand above the songs and shrink into the bar. On a tablet the song that plays turns its row into the player, with *Next* beside pause. On a computer its row opens with the cover and a wave you can click. Point at a song there and its number turns into *Play* while its cover lights up in the playlist's picture, or point at a cover to find its song.
- **New audiobook and podcast pages**: In the Material style on phones, tablets and computers, an audiobook opens with the time it still takes, counted at your speed. Under it the whole book lies on one line, one part for each chapter. Slide along the line to go anywhere, and one tap brings you back to where you were. Speed and *Add bookmark* are beside the cover, and chapters you have heard fold away. A podcast opens with how many episodes are new. Every episode has a circle with its minutes that empties as you listen: tap the circle to play, or tap the title to read what the episode is about, right in the list. The chapter or episode that plays turns its own row into the player.
- **Playlists you drop songs into**: In the Material style, a playlist is now a pocket with the covers of its newest songs looking out at the top. *Add to playlist* shows your playlists with the one you used last first. Tap one and the song flies in, tap it again and it comes back out, so there is no *Done* to press. A playlist that holds only some of the songs you picked says how many, and a tap adds the rest. *New playlist* opens in the same place with a name ready to use. A new playlist from the Library can also take a folder or a file, and shows its covers before you save it. On a tablet, hold a song in the Library and drag it: your playlists rise from the bottom of the screen to take it, and the ones in the bar beside the page open for it too. On a computer, drag songs onto a pocket in the sidebar, or onto *New playlist* above them, and in *Add to playlist* type a few letters and press Enter.
- **A new navigation bar on tablets**: In the Material style, a tablet held sideways has its tabs in a floating bar beside the page, and the tab you are on carries its name. Under them wait the first three playlists of your Library as pockets, with a badge on the one that plays. Tap one to open it, hold it for its menu, or drop songs onto it. Held upright, the bar and the player share one row: the bar stands in the middle, and moves aside when music starts and the player comes out from behind it.
- **An equalizer you pull into shape**: In the Material style, the equalizer is now one large shape in the colors of the cover. Pull it up or down with a finger, or draw across it to set several bands in one go. Words under it, from *Deep* to *Air*, say what each part does to the sound. The shape behind it is the song without the equalizer: both are named above the shape, and a tap on *Without* hides the one behind. Hold *Hold to compare* to hear the song without it. Presets show their own shape, and your last own sound stays beside them. In *Parametric*, tap the shape to add a filter, move it, and drag its handles to make it wider or narrower. Tablets and computers have the presets beside the shape.
- **The right sound for your headphones**: *AutoEq* on the equalizer page evens out more than 6,000 headphones and earbuds, using measurements by oratory1990, crinacle, Rtings and others. Connected headphones are recognized by their name, or you can search for the model. The correction plays under your own preset, is remembered for each pair and works offline once you have chosen it. It is available in both styles, on every device.
- **A new page for a song's details**: In the Material style on phones, tablets and computers, a song's details open with its cover and *Play* on its corner. Pull the cover to the next song and only the facts that differ change; on a computer, use the arrows or the arrow keys. *Check* reads the whole file once, draws its sound and tells you whether the file is what it claims to be, with the loudness, the peaks and the rest under it. Tap any fact to copy it. Tap the lyrics to read all of them, and on a wide screen they stay beside the facts and follow the song. When the file is gone, the button on the cover downloads it again.
- **A sleep timer that lets you fall asleep**: In the last minute the music now gets softer until it stops. Over Cast, Direct USB and bit-perfect output it still stops at once. In the Material style on phones and tablets the timer is also a flower: turn it with a finger, five minutes a petal and up to two hours, or tap a time. The player then shows what is left at the top, offers ten more minutes at the end, and goes dark with the music until you touch it.
- **The sleep timer on computers**: In the Material style on a computer, the flower opens on a card above the player. Turn it with the mouse wheel, drag it, use the arrow keys or type the minutes. A small pill above the player then shows what is left and offers ten more minutes at the end.
- **A new way to connect your devices**: In the Material style on phones and tablets, *Settings > Devices* opens with your phone and your computer side by side. The cover of the song sits in the one that plays. Tap the other one and the music moves there, or let both play together. *Connect a device* shows what is on your network; choose one, and once it is connected its covers and songs come in as you watch. The six digits you compare are now six colored shapes on both screens, on computers and in the Mornye style too, so you see at a glance whether they match.
- **Devices on computers**: In the Material style on a computer, *Settings > Devices* now shows this computer beside your phones, with the cover in the one that plays. Click another one and the music moves there. To pair a phone, scan the code on the large page that opens, or enter its six digits on the phone.
- **Listen while a large folder is still being added**: The songs of a new folder now appear in the Library as they are found, not only once the whole folder has been read. On the first Home, *Start listening* shuffles the ones already there.
- **Listening statistics you can touch**: In the Material style on phones and tablets, the page now has one large chart. Tap a day or slide along the bars to see how long you listened, the song you heard most, and the top artists and songs of that day. Switch to the year and the days pile up into months, and any month opens into its own days. The page also says how a period compares with the one before, and you can go back to earlier weeks, months and years.
- **Listening statistics on computers**: In the Material style on a computer, one wide chart now fills the page. Point at a day or month to see how long you listened and what you heard, click to keep it, or drag across several to add them up. The top artists and songs below follow what you picked, and you can play those songs or save them as a playlist.
- **A Library made of covers**: In the Material style, the Library shows larger covers with fewer marks on them. Change from Songs to Albums or Artists and the covers gather into their album or artist instead of the page changing at once. On phones and tablets, pinch to choose how many covers fit in a row. On a computer, use the slider beside the tools, Ctrl or Cmd with the wheel, or a pinch on the trackpad. Artists have their own shapes, genres are colored cards with covers, and the song that plays changes its shape. The number of songs or albums stands beside the title, search opens from its button beside the other tools, and *Albums* or *Singles* is now a choice in *Filter*.
- **Moving background in the Material style**: The cover's colors can now drift slowly behind the Material player too, on phones, tablets and computers. Turn it on in *Settings > Player > Moving background*. It is off by default and stands still while music is paused.
- **Search as covers**: In the Material style on phones, tablets and computers, turn on *Settings > Layout > Search as covers* and the songs, albums and artists you find lie on each other like record sleeves, each in the color of its cover. One stands open. Tap another and it opens instead. Its one button downloads the song, shows how far the download is, and plays the song when it is there. To download several, hold a song and slide over the ones next to it, or drag over them with the mouse. On a computer and on a tablet held sideways the sleeves stand side by side, and on a computer the arrow keys, Enter and Space work them. Tap the search field and what you opened last is there, with *Paste a link* and *Import a list* above the keyboard. It is off by default, and Search keeps its list.
- **New pages from your extensions**: In the Material style on phones, tablets and computers, what an extension shows on Search now opens with large pictures you can turn, and the page takes on their color. Songs stand in short lists beside each other, a chart has its first song in large, artists have their own shapes, albums lie together as a wall and playlists are posters. One tap downloads a song and its row fills as the download goes on, then the same button plays it. An extension can also offer moods and genres. With more than one such extension, the flower in the search field changes between them.
- **The whole list behind a title**: The arrow beside a title on those pages opens a page of its own. All its covers stand behind the large title and slide past each other as you scroll. Below them albums and playlists lie as a mosaic with some of them large in their own color, artists stand in their shapes, a chart starts with its first three, and a mood has its own color. *Albums* and *Playlists* narrow a mixed list to one kind, and one button downloads a whole list of songs.
- **Recommended for you, to hear first**: In the Material style on phones, tablets and computers, the songs Mornye suggests on Home now stand in short lists. Tap one to hear its preview, and a ring on its cover shows how far it is. The button beside it downloads the song: its row fills while it comes in, and then the button plays it. Tap the title and the page opens under a wall of the covers, with *Download all* and more songs for the genres you have most. A song you download stays where it is while you look around.
- **A new Extensions page**: In the Material style on phones, tablets and computers, the page opens with one moving picture that shows what an extension can bring: songs, lyrics, covers, new releases. Pick a tab under it and the picture turns into that, and the list below keeps only the extensions that do it. What you have installed comes first, with the updates that wait. Tap an extension and its own page grows out of its icon, in the color of that icon: what it brings, whether its service answers, its options and what it is allowed to reach. An extension without a picture gets its first letter in a shape and color of its own.
- **Pick a quality, and it downloads**: In the Material style on phones, tablets and computers, what opens before a download is now one short list. The cover lifts out of the song's row, the quality you picked last from that extension stands out in the cover's color, and one tap downloads: the line fills, a check lands and the cover goes home. With more than one extension their icons stand in a row, and a tap on another one changes the list to its qualities. A mark on each icon says whether its service is online, has trouble or is offline, and the list opens on one that is not known to be offline. Without any you can add one right there, and its qualities follow in the same place. For several songs it shows their covers and how many there are.
- **Notifications and widgets made of your covers**: The progress of a download now shows the songs on their way, one piece of the bar for each, in the colors of their covers, and when it is done the notification shows what it saved. New episodes, new songs in the Library, transfers between your devices and work on many songs look the same way. The player widget on Android and iPhone and the downloads widget on Android have a new look with large covers. *Settings > General > Notifications and widgets* lets you choose the shape of the covers, whether their colors are used, what the status bar counts and what Mornye may notify you about. A player widget set to *Classic* stays as it is, and on Android *Detailed* is still in the widget's settings.
- **A notification for new versions**: On Android and computers, Mornye now tells you once when a new version is out, with what has changed. *Skip this one* keeps quiet about that version. Turn it off in *Settings > General > Notifications and widgets*.
- **Updates in a sheet of their own**: In the Material style on phones, tablets and computers, a new version now opens with a moving picture and its three biggest changes, and the whole list is one tap away. While it downloads, the app's icon fills up and you can go on using Mornye. If the download stops, the next try goes on from there. On a computer, a small card in the corner tells you first, and Mornye only restarts when you say so. If you missed several versions, each has its own tab.
- **A player in the menu bar and the tray**: On macOS and Windows, the menu of Mornye's icon now opens with the cover, the title and the controls, and with the songs that are downloading. *Identify a song* is there too, also on Linux.
- **More for the keyboard on a computer**: *Shuffle* and *Repeat* now have shortcuts: Ctrl or Cmd with S, and Ctrl or Cmd with Shift and R. Shortcuts you have set yourself come first. *Delete* or *Backspace* takes the chosen download off the list and asks first while it is still running. Mornye's icon now always stays in the menu bar or the tray, and on a Mac it is Mornye's own mark. Thanks @Amonoman.
- **Settings back in the navigation bar**: In the Material style on phones and tablets, turn on *Settings > General > Settings tab* and Settings takes the place of the Radio tab at the end of the bar. The profile picture on Home, which opened Settings, goes away meanwhile. Turn it off and Radio is back. If you had already turned Radio off, Settings now shows in the bar by itself.
- **Keep the player expanded on a computer**: In the Material style, the player at the bottom opens under the pointer and shrinks while you scroll. Turn on *Settings > Layout > Keep the player expanded* and it always stays wide with its controls. It is off by default.
- **Small windows on a computer**: The Mornye window can now be made as narrow as a phone and as low as a few rows, in both styles. A narrow window shows one page with the tabs at the bottom. A low one becomes the player, with its cover, the buttons and, if you like, the lyrics, and the page is back as soon as there is room for it. Now Playing, the Library and Settings fit too.
- **A sidebar with your width**: In the Mornye style on a computer, drag the edge of the sidebar to make it wider or narrower. The button at its top, a double click on the edge or the keyboard shortcut folds it to icons, and pointing at one shows its name. In a narrow window it slides over the page and closes once you have picked something.
- **AirPlay on a Mac, and BluOS players**: On a Mac, the player has an AirPlay button that plays your music on a HomePod or another AirPlay speaker. If the window has no room for it, it waits in *More*. Where you cast to a TV, Mornye now also finds BluOS players, such as a Bluesound NODE.
- **Audio output, set by hand**: In the Material style on phones, tablets and computers, *Settings > Sound > Output* now has one choice of what your songs play through: *Automatic*, *USB DAC*, *USB DAC, direct* or *Hi-res player* on Android, and *Automatic* or *Exclusive* on a computer. The way you choose says what it is doing and brings its own settings: the sample format or bit depth, the sample rate, the buffer, the resampling filter, AAudio's sharing and performance mode, and how much audio waits on the USB bus. The new playback engine has a format and a buffer to set too. Below them the page lists what your device can do, and *Reset manual settings* puts every value back. Your earlier choice is kept, and nothing sounds different until you change a value.
- **A song's tempo in BPM**: *Speed and pitch* now shows how many beats a minute the playing song has. Type the tempo you want, such as 180, or step it up and down, and the song plays at the speed that gets it there. The number comes from the song's tags, or Mornye listens to a few parts of the song. If it is half or twice what you feel, *÷2* and *×2* put it right, and *Tap the beat* sets it with a few taps along with the music. A song can play from half to twice its own tempo.
- **Gain for songs that are too quiet**: *Gain* plays your music up to 12 dB louder or quieter than it was recorded, without turning the equalizer on. Find it in the player's *More* menu, as a button in the Material player on a computer, or in *Settings > Sound*. It counts for everything, or turn on *Remember for this song* and only that song, show or book keeps it. Very loud moments may sound squeezed when you turn a song far up, and some outputs, such as bit-perfect USB, play songs as they are and leave the gain out.
- **An opening made of your covers**: The app now opens in the color of its icon with the Mornye mark playing. In the Material style, covers from your Home come out and circle it while the page gets ready, then the page opens around them and each one flies to its place. In the Mornye style, the icon lifts off the screen with your covers standing on both sides of it, then grows into the page while they turn to you and fly to their places. If the app starts on another tab, or Home has no music yet, it opens through a soft shape, or straight out of the icon in the Mornye style. On Android 12 and later the first screen has the color of the icon you chose. With reduced motion it only fades.
- **A white app icon**: *Settings > Appearance > App icon* also offers the Mornye mark in dark teal on white, on Android and iPhone.

### Improved

- **Smoother, most of all on simpler phones**: In the Material style on phones, the player opens and closes more smoothly, because the page behind it no longer has to be drawn again at every step. Albums, playlists and the Library scroll more evenly, also while songs download, and the marks of songs you have are there before you reach them. Phones with a slow processor or little memory do less work in sheets, tabs, lyrics and covers, and their pages slide in instead of appearing at once. Fast phones with 6 GB of memory now get the full animations. On Android, changing songs no longer waits for the cover in the notification.
- **Performance mode**: On Android 13 and later, Mornye now asks your device for more speed while you scroll or a page opens, so fewer frames come late. It is on by default, pauses by itself in Battery Saver, and you can turn it off in *Settings > Appearance > Performance mode*. Devices that do not offer this do not show the switch.
- **One sheet from start to finish**: In the Material style, what you pick in a menu now goes on in the same sheet instead of closing it and opening another. *Edit metadata*, *Re-enrich*, *Convert*, sending, renaming, downloading again and saving an equalizer preset all lead from page to page, and *Back* returns to the page before with everything as you left it. The same goes for actions on several songs at once. On a phone, a short question, such as whether to delete a song, is a card in the middle of the screen: the sheet itself rises into it, and *Cancel* lowers it back to where you were.
- **One browser check for several extensions**: After an upgrade, supported extensions can share browser verification on the same device once the service enables migration. Each provider keeps its own sign-in and download allowance.
- **Sheets that say it with a picture**: In the Material style, a download folder that is out of reach, news from the developer, a check in the browser and work on many songs now open with a moving picture that shows at a glance what they are about. Once you have chosen the folder or passed the check, the same sheet confirms it and closes by itself. Work on many songs ends with what was done, and it goes on if you close the sheet. News in either style can now open the page of the app it is about, and when there is more than one message they follow each other in the same place.
- **Lyrics no longer look cut off at the top**: In the Material style, lyrics in the player run on to the top edge of the screen. They blur softly under the buttons, and once the buttons hide only a thin blur stays behind the status bar. In the Mornye style, they pass right under the cover and title instead of stopping short of them. The line being sung stays where it was.
- **Lyrics that move with the song**: With word-by-word lyrics, the next line now glides into place in the pause before it is sung, so it is there when the singer begins. The view hurries to a quick line and takes its time in a slow song. Backing vocals appear together with their line, dimmed until they are sung, and lines keep the same distance from each other. Thanks @mattgit-stuff.
- **Long notes rise letter by letter**: When the singer holds a word, its letters now rise one after another as the color gets to them, stand a little higher while the note lasts and settle again at the end. In the Mornye style, a soft glow follows them. Scripts with joined letters, such as Arabic, still rise as whole words, and slower phones keep the plain color sweep. Thanks @mattgit-stuff.
- **Swipe between Library pages from a list**: In the Material style on phones and tablets, a list of songs can now be swiped sideways to the next Library page, as a grid can. Pull a song a little and let go to play it next or add it to the queue, as before. Flick it, or keep pulling past half the screen, and the page turns instead.
- **Tidier messages**: In the Material style, the short messages at the bottom of the screen, such as "Song removed" with *Undo*, now fit in one row with a real button, about half as tall as before. A new message changes the words on the one that is already there instead of blinking out first. On phones and tablets, tap a message or pull it down to close it.
- **Sheets that stay still**: Menus, sheets and dialogs no longer jump, blink or lose their content while something in them loads. They rise together with the keyboard, and settings that come and go with a switch slide in and out.
- **Choose where an artist opens**: Tap the name of an artist you have in your Library, and Mornye asks whether to open your own albums and songs by them or to look them up online. Your own open at once, without a lookup. Artists you do not have still open online right away. In the player, the menu's *Go to Artist* first asks which artist you mean when a song has several.
- **A calmer Library and Home**: Covers, counts and buttons no longer pop in or flash a loading mark when you open the Library, change its pages or search. Picking songs does not make the list jump, and shelves on Home that load late fade into the places held for them.
- **Songs that open in one piece**: Tap a song in the Library and its details now arrive complete, with the explicit mark, the bitrate and *Check* already in place instead of appearing afterwards. The cover keeps its shape on the way, and in the Material style *Play* grows out of its corner as it lands. Albums and playlists open with the same button.
- **Pages that arrive complete**: Albums, playlists, mixes, artists and genres open with their cover, colors and buttons in place instead of filling in a moment later. So do online albums and artists, radio, podcasts and audiobooks. What has to be looked up, such as a portrait or suggestions, opens smoothly in its own place and no longer pushes the page around.
- **Tap a tab again to go back**: Tap the tab you are already on and an open album or page closes. Tap once more and the list glides back to its top, however far down you were. It works on phones, tablets and computers, in both styles.
- **Pull down to find new songs**: In the Material style, pull the Library down and Mornye looks through your folders for songs you have just copied there, then says how many are new.
- **A player that answers**: In the Material style, tap the length at the end of the line to see how much of the song is left, and the player remembers it. When a song starts over or the next one begins, the line glides there instead of jumping. On the last song of the queue, *Next* bumps against the end so you know nothing follows.
- **Songs that change in one piece**: When the next song starts, its cover, title, marks and lyrics change together, and a cover that needs a moment fades in. On a computer, the sidebar, the lyrics panel and menus no longer jump or flash as they fold, move or close.
- **Larger player buttons in landscape**: In the Material style on tablets, and on phones held sideways, *Previous*, *Play* and *Next* now run from edge to edge under the times, as they do on a phone held upright.
- **Lists that read more easily**: Songs sorted by date are now grouped under *Today*, *Yesterday* and the days of the week. In English the app says "songs" instead of "tracks" in lists and messages, large numbers are written as 1,204, quality as 320 kbps, and a folder as *Music › Albums* instead of its full path on the device.
- **The keyboard steps aside**: On phones and tablets, scrolling through what you searched for in the Library, a playlist, Radio, podcasts, audiobooks or the Store closes the keyboard.
- **Quick play stays put**: When songs are added to your Library, the songs already shown in *Quick play* on Home keep their place for the rest of the day instead of all changing.
- **Songs with covers in the Mornye style**: On a computer, a button beside the search field of *Songs* now switches between the table and a list with covers and more room. Until now that choice was only in *Settings > Appearance*. In the table, the row under the pointer lights up.
- **Accounts you recognize**: In the Material style, Discord, Last.fm, Libre.fm and ListenBrainz stand in *Settings > Accounts* with their own logos, and a check marks each account that is connected.
- **Romanized lyrics outside the player**: Under *Settings > Lyrics > Lyrics on lock screen*, choose *Romanization* in *Preferred lyrics*, and the lock screen, the notification, the widget and Android Auto now show the same romanization as the player. It is worked out on your device for Punjabi, Hindi, Korean, Chinese, Cyrillic and Japanese kana. Before, only romanization saved in the song showed there. AI translations you have already made show too. For Android Auto, also turn on *Also in the notification*.
- **Romanized lyrics on top**: The lyrics menu in the player now has *Romanization as main line*. It puts the romanized text in the large line and the original under it, and the same place switches back. Until now this was only in *Settings > Lyrics*, and it skipped many songs whose words light up one by one.
- **Lyrics sources that still work**: Paxsenix now only offers lyrics from Apple Music, so Netease, Musixmatch, Spotify, Deezer and YouTube are gone from *Settings > Lyrics > Lyrics Provider Priority*, together with their three options. The source that was called *Apple Music* is now called *Paxsenix*. The rest of your order stays as it was.
- **Mornye Link in your language**: Its pages, which were still partly in English in most languages, are now translated into every language the app offers. Older texts that said the wrong thing are corrected, and Russian and Ukrainian count 21, 31 and so on correctly in more places.
- **Mornye Link over a hotspot or a cable**: Your phone and computer now also find each other over the phone's own hotspot and over USB tethering, even while mobile data stays on.
- **Lyrics for duets and names in two scripts**: Lyrics are now found more often for songs with several singers, and for songs that a service lists under a name in another language or script.
- **Less work on Linux without a graphics driver**: On computers that draw the screen with the processor alone, playing music now takes much less of it.
- **Download All asks once**: *Download All* on a playlist, in Loved or on a page from an extension now goes straight to the choice of quality, which already says how many songs there are. The question before it only comes when you turned that choice off, because the download would start right away.
- **AutoMix while your DAC is away**: With bit-perfect output on and no USB DAC connected, AutoMix, gapless playback and volume normalization now keep working. They rest again once the DAC is back.
- **Auto Scan also clears deleted downloads**: With *Auto Scan* on, Mornye now checks all your downloads after each scan, not just a few each time you open the app. A download whose file is still gone the next time you start Mornye leaves your history. Songs from your music folders already leave the Library with the scan, and the setting now says so. Songs on a drive or memory card that is not connected stay.

### Fixed

- **Extensions that could not start**: On some phones the system loses the key that protects the settings of your extensions. After that, extensions that need a browser check stopped starting for good, with "device verification storage unavailable". They start again and ask you to sign in once more.
- **Tags you did not touch**: Saving an edit, a cover or lyrics, and *Re-enrich*, could empty other tags of a song in its file or in the Library. Only what you change or choose is written now.
- **Freezes on some phones**: On the vivo 1920, TECNO LI7, POCO X8 Pro and Pixel 10 Pro XL, the player could freeze with its parts drawn over each other, or the app stopped responding. Mornye now draws the screen in another way on these phones.
- **Play again over Bluetooth**: On Android, *Play* on headphones or in the car could do nothing after a pause, and other players could not start either. The music now goes on, and another app can take over while Mornye is paused. The short click before a song is gone too.
- **Direct USB with the screen off**: With *USB DAC, direct*, the music stopped when you left the app or locked the phone. It now goes on. When you turn it off, your DAC is handed back to Android without unplugging it, and its volume only goes up again once the sound has ended.
- **Direct USB without clicks**: With *USB DAC, direct*, a pause, going on or a change of song could cut into the sound. It now fades within a few thousandths of a second instead.
- **USB DAC with songs on a network drive**: On Android, a song from your network storage could play without your DAC while the Library was being scanned, or when the connection dropped for a moment. Mornye now fetches the song you want to hear first, and tries once more while the player waits.
- **Black window on Linux**: On Zorin OS, 5.6.0 opened with a black window. The app now shows there again, with the title bar of the system.
- **Right-click on a computer**: Letting go of the right mouse button could choose the row under the pointer, such as *Play next*, as soon as the menu opened. The menu now stays open until you choose.
- **Lyrics that fill the screen again**: On some Android phones, the lyrics in the player no longer filled the screen by themselves. They do again, also after you close the queue. In the Material style, the line you drag now stays under your finger while the buttons fold away.
- **Previous with Shuffle on**: After you opened the app again, *Previous* only started the same song over. It now goes back to the songs under *Played*.
- **An equalizer without jumps in volume**: On Android, a song could start distorted or too quiet with the equalizer on, and seeking with a low *Preamp* could be loud for a moment. Both are fixed.
- **Songs Windows could not play**: When Windows cannot read a song from your computer, Mornye now tries it once more in another way before it gives up, and tells you when the file has to be copied again.
- **Cancel in the download notification**: On Android, *Cancel* in the notification could leave the app hanging. It now answers at once, and songs that were not finished are shown correctly when you come back.
- **DAC and hi-res output for songs in a chosen folder**: On Android, *USB DAC*, *USB DAC, direct* and *Hi-res player* could not open a song when Mornye only had access to its folder, and played it the normal way without saying why. They now open it.
- **Song titles on busy covers**: In the Material style with the full screen cover, the title and artist in the player could disappear into the picture behind them. The cover now blends into the page's color just above the title, so the text stays readable on any cover, in the light and dark theme.
- **Lyrics without a flash**: With lyrics timed to each word, a line that had just been sung went dim, lit up again and only then faded, most visibly in the Mornye style and with a translation under it. It now fades in one go. Thanks @mattgit-stuff.
- **The right name under the lyrics**: Lyrics from LyricsPlus were credited to Paxsenix, and other sources could show up as "Zarz-LRC (cached". Each source now appears under its own name.
- **One font on every button**: In the Mornye style on Android, Windows and Linux, some buttons, such as *Shuffle* above your songs, showed the font of the system instead of the app's. They use the app's font now, also one you chose yourself.
- **Leaving a search with Back**: On Android, Back took you out of the results but left your words in the search field, with "No results" below them. Back now clears the field too.
- **Downloads that left the History**: On Android, playing, sharing or exporting a list no longer takes songs out of *History* while Mornye has no access to your music files.
- **Downloads keep their format**: When another source steps in for a download, the song stays in the format that source delivers, unless you asked for a conversion. A source with only one quality now uses it by itself.
- **Casting that repeated a song**: Some DLNA players played the same song again instead of going on. The queue now moves to the next song.
- **ReplayGain after editing**: New *ReplayGain* values now count right away, also for the songs that come next, and they are read for songs in a folder you chose on Android.
- **Foldables at full speed**: After you fold or unfold the phone, or choose another screen resolution, Mornye asks for the fast refresh rate again. Before, its animations could stay at 60 Hz.
- **Window buttons on a Mac**: With macOS dark and Mornye light, or the other way round, the red, yellow and green buttons lost their edges and looked flattened. They now follow the theme you chose in Mornye.
- **Messages beside the sidebar**: On computers, a short message such as "Added to queue" stretched over the whole window and covered the sidebar, and in the Mornye style the player too. In both styles it now has the width of the player and stands just above it, also after you make the window narrow and wide again.
- **Now Playing in a narrow window**: On computers, in the Material style, the cover, title and buttons of Now Playing ran past both edges of a tall, narrow window. They now fit, and the row of small buttons no longer touches *Play*.
- **The scan as the app opens**: On computers with *Auto Scan* on, a slow start could show "Couldn't scan your music folder" although nothing was wrong with the folder. Mornye now scans once it is ready.
- **Songs you have not downloaded yet**: On computers, *Show details* in the right-click menu of such a song in Loved or a playlist started its download. The menu now says *Download* there, and for several songs at once it tells how many are missing.
- **Home stays put during a download**: When a download started or ended while you were further down on Home, the whole page moved up or down a little, and a tap could land on the wrong song. The page now stands still.
- **Popular songs with large text**: On online artist pages, large text cut off the last rows of *Popular*. All five now have room.
- **Artists you open from your profile**: On phones, tapping an artist on your profile or in *Listening statistics* opened from Settings showed Settings again, with the artist's page hidden behind it. The page now opens in front.
- **Artists listed once in the Library**: In 5.6.0, songs by several artists made extra entries such as "Ana, Ben" beside Ana. Each artist is now listed once again, with the shared albums and songs on their page. Compilations stay under *Various Artists* instead of adding every singer on them.
- **Album covers on Discord**: *Discord Rich Presence* often showed the Mornye logo instead of the cover for songs from your own files, above all for less known ones, because the search for the cover ran out of time although it had found it. It now stops at the first extension that knows the song, even if your file names its album differently. Songs none of your extensions know still show the logo.
- **An artist's picture from the first moment**: Opening an artist from the Library showed one of their album covers for a moment before their picture. The page now opens with the picture you tapped.
- **Artists without a photo**: Some artists in the Library showed a gray figure, the picture a service draws for anyone without a photo. They now show one of their album covers.
- **Genres without covers**: In the Material style, many genres in the Library showed a note although their songs have covers. Covers that are only inside the song files now show there too.
- **Covers of downloaded albums**: The Library could show another cover for an album than the album's own page, for example after you changed the picture in its files. Both now show the one in your files, and *Force Full Scan* also notices new pictures in downloaded songs.
- **Animated covers in the Material style**: *Find Missing Artwork* in the Library settings only offered to look for animated covers in the Mornye style. The Material style, which shows them too, now offers it as well.
- **App icon**: On Android and iPhone, choosing another app icon in *Settings > Appearance* had no effect in 5.6.0, and the Christmas icon did not appear. Both work again.
- **Now Playing in CarPlay**: While a song played on the iPhone, the car's Now Playing page could stay empty. It shows the title, artist, cover and controls again, also when you connect to the car in the middle of a song.
- **The player widget on iPhone**: If Mornye was installed with a sideloading tool, the widget kept saying "Choose music in the app" while a song played. It now shows the song.
- **Several computers in Mornye Link**: With several computers paired to a phone, each of them gets the covers of the phone's songs and can play them, not only the computer the phone last played on.
- **Mornye Link while the phone is locked**: On Android, a phone that shares its music with another device now stays connected when you lock it or switch to another app.
- **Mini player on tiling desktops**: On Sway and other desktops that choose the size of a window themselves, the mini player stayed half see-through and did not react to clicks. It now fills the window it gets and works at any size. With a larger *Interface size* its right side is no longer cut off, on any computer.
- **Delete where you put it**: In the Material style, *Delete* always went to the end of the bar for selected songs, even if you had moved it to the front in *Buttons when selecting*. It now stands where you put it.
- **Back buttons that fit**: In the Material style, the back button at the top of a page was larger than the buttons beside it, and touched the page's name once you scrolled. It now has their size and keeps its distance.
- **Fields you can see when adding a connection**: In the dark theme on phones, the fields for a NAS or music server had the color of the card behind them, so you could not see where to type. They stand out now, in every theme.
- **Cancel and Save stay on the screen**: In the lyrics editors, the two buttons ran past the edge with large text or on a narrow screen. Save now goes under Cancel when both do not fit.
- **No frame around the app**: On Android 17, pressing a key on a connected keyboard put a thin green frame around the whole app. It is gone, and the app still marks the button you are on.
- **The player's bounce as it opens**: In the Material style on phones, Now Playing goes slightly past the top and settles back again when it opens, by a tap or a swipe up. In 5.6.0 it stopped dead instead. The rows of buttons are also no longer cut off by a straight edge on their way up.

## [5.6.0] - 2026-12-24

### Added

- **A new look for the Material style**: The Material style has been redrawn for phones, tablets and computers so that pages are less crowded. Songs, settings and actions sit in grouped boxes, the navigation bar and the mini player float over the page, the top bars let the page show through, and the colors still follow your theme. The Mornye style and Android TV keep their look.
- **Settings you can read at a glance**: In the Material style, long Settings pages are split into shorter parts with named groups, and many options show a small drawing or a live preview of what they change.
- **Find a song inside a playlist or folder**: An opened playlist, Loved, Wishlist or Library folder can now be searched by title, artist or album. On a phone, choose *Find in this list* in the page's *More* menu, or tap the search button in a folder; on a computer, type in the short field in the toolbar. A song you play from the results carries on through the whole list, not only the matches.
- **Copy your music to a portable player**: *Transfer to device*, on a playlist, a Library folder or a selection of songs, copies your downloaded songs to a folder on a music player or an SD card, on Android and on a computer. Songs are sorted into folders by artist and album, files already there are skipped, and your originals stay where they are. You can choose the audio format, save the playlist as an M3U8 file, and pick *Rockbox* for shorter paths and a cover image in each album folder.
- **App icon in your color**: On Android and iOS, *Settings > Appearance* has an *App icon* choice with the Mornye mark in several colors. *Match the app color* picks the icon closest to the app's color. The icon changes once you leave the app.
- **Choose the buttons shown while selecting songs**: In the Material style, *Settings > Appearance > Buttons when selecting* lets you drag the actions you use most into the bar that appears when you select songs. The others stay under *More*.
- **More for the mouse and keyboard in the Material style**: On a computer, the Library and the Store have a short search field in the toolbar, Ctrl or Cmd with the wheel sizes the Library's cover grid, songs in Up Next have a right-click menu, the arrow keys move the selection in the song table, and Tab moves between the page, the player bar and the sidebar.
- **More room for artwork and lyrics** in a resizable borderless window. Now Playing hides the title bar by default. Move the pointer to the top edge to bring back the window controls without shifting the lyrics. In *Settings > Appearance*, you can also hide the bar everywhere or keep it visible.
- **Move the music between your devices**: Under *Devices*, your phone lists the other phones connected to the same computer, or to a phone you share, and shows which one plays. Choose one and the music moves there; if it cannot, the music keeps playing and Mornye says why. Each phone decides with *Let other phones move the music*. It starts on with a computer and off with a shared phone. Every phone needs this version.
- **The player widget's earlier look on Android**: In the widget's settings, *Layout* now offers *Classic* beside *Detailed*. Classic draws the widget the way it looked before 5.5.5, with the cover, title and controls and without the progress line, times or the extras of the largest size. Style and Transparency still apply. Widgets you already placed keep their look until you choose Classic. The preview in the settings now shows the widget at the size it has on your home screen, since the two layouts differ most in small and large sizes, and a line under Layout says what the chosen one does.
- **Choose what each paired device may do**: In Mornye Link on your computer, click a paired phone or Subsonic app to see what it may do there: control the player, browse the Library, play songs, copy songs, sync playlists and history, sync settings, and change or delete files. Turn any of them off and it applies at once, even while the device is connected, and one device's choices leave the others alone. Devices you paired before keep everything they could do, and so do new ones until you change it. The same page opens for the phones you share your phone with.
- **Choose what each computer may do on your phone**: On your phone, Mornye Link has a "What Studio may do" row for each paired computer. There you choose whether it may control your phone's player, show and play your phone's songs, delete them, send songs and links to your phone, and sync playlists, history and settings. The switches already on the Mornye Link page still apply. When your phone says no, the computer tells you what is not allowed and where to allow it.
- **Live download progress on Android 16 and later**: While songs, podcast episodes or an app update download, or an action runs on many songs, the progress now stays at the top of your notifications and on the lock screen, with the percentage or the number of finished songs in the status bar. Copying songs with Mornye Link shows there too. To turn this off, open the app's notification settings in Android.
- **Pause or cancel from the notification**: On Android, the download notification now has *Pause*, *Resume* and *Cancel*, and shows how many songs are done. Cancelled songs stay in the list, where you can try them again. Actions on many songs can be cancelled from their notification too.
- **Hold the app icon for shortcuts**: On Android, touch and hold the Mornye icon to shuffle your Library, play Loved, identify a song or search.
- **Identify a song from Quick Settings**: On Android, edit the Quick Settings panel and add *Identify a song*. One tap opens Mornye and starts listening.
- **Go on with a song on another Android device**: Android 17 can offer the app you have open on your other devices. Accept it there, and Mornye plays the same song from the same place, if that device has it, or searches for it.
- **Downloads go on while your iPhone is locked**: On iOS 26 and later, downloads keep running after you leave the app or lock the phone, and a Live Activity shows how far they are. Before, iOS stopped them after about half a minute.
- **Progress on the Lock Screen and in the Dynamic Island**: On iOS 17 and later, downloads, actions on many songs and copies with Mornye Link show how far they are in a Live Activity, with the number of finished songs, the speed and the time left. Pause, resume or cancel downloads right there. When iOS puts Mornye to sleep, it says so, and opening the app goes on. Where iOS 26 keeps the work running by itself, you see the system's own Live Activity instead.
- **Start from the app's icon on iPhone and iPad**: Hold the Mornye icon on the Home Screen to shuffle your Library, play Loved, identify a song or search.
- **Siri, Shortcuts and the Action button**: Say "Play music with Mornye" and then the name of a song, album, artist or playlist, or "Shuffle my Library in Mornye", "Play Loved in Mornye", "Continue playing in Mornye", "Identify a song with Mornye" or "Search in Mornye". The same actions are in the Shortcuts app, where you can put them on the Action button or in an automation. Music starts without opening the app. Needs iOS 16 or later.
- **Mornye in Control Center and on the Lock Screen**: On iOS 18 and later, add *Play or Pause*, *Shuffle the Library* and *Identify a Song* to Control Center, the Lock Screen or the Action button. On iOS 17 and later, the player widget also comes in the three Lock Screen sizes, with the song and a play button.
- **Animated covers on the iPhone's Lock Screen**: On iOS 26 and later, a song whose animated cover is saved on your device now shows it moving on the Lock Screen too, when the cover has a shape iOS accepts there. It follows *Animated artwork* in *Settings > Playback*, never downloads anything by itself, and stays still in Low Power Mode and with Reduce Motion.
- **Your music in the iPhone's search**: Swipe down on the Home Screen of your iPhone or iPad and type the name of a song, album, artist or playlist in your Library. Tap a song to play it, or an album, artist or playlist to open its page. The list stays on your device and follows your Library when songs are added or removed.
- **Holiday snow**: From 15 to 31 December, the Material style on phones and tablets lets a light snow fall behind the Home, Library, Radio, Store and Search pages. It settles on the mini player, where a swipe along it brushes it off, and it melts away when you open another page. During those days *Settings > Appearance > Holiday snow* turns it off.
- **A Christmas app icon**: From 15 to 31 December the app icon wears a Santa hat and stands in the snow. In the Material style on Android it comes with the holiday snow by itself, unless you have chosen another icon, and *Holiday snow* turns both off. On iOS and in the Mornye style, choose it in *Settings > Appearance > App icon*. After 31 December the usual icon returns the next time you open the app. On macOS and Windows the icon changes in the Dock or the taskbar while Mornye is open, and *Settings > Appearance > Christmas app icon* turns it off.
- **Actions in the app icon's menu on a computer**: Right-click Mornye in the Dock on macOS, in the taskbar or Start menu on Windows, or in the dock or app list on Linux, and choose *Shuffle library*, *Play Loved*, *Identify a song* or *Search*. It works while the window is hidden, and on Windows and Linux it also starts the app. On macOS the menu also has Previous, Play or Pause and Next while a song is loaded.
- **Download progress on the app icon**: On a computer, the icon in the Dock on macOS, in the taskbar on Windows and in the docks of Linux desktops that support it, such as Ubuntu and KDE Plasma, shows how far the whole download queue is. The bar stands still while downloads are paused and goes away when they end.
- **Pair by scanning a code**: When you pair a phone in Mornye Link, the computer now also shows a QR code. On the phone, open Mornye Link and choose *Scan code* instead of typing the six digits. It also works between two phones. On Android it needs Google Play services, and an iPhone or iPad asks for the camera the first time. The digits still work everywhere.
- **Native DSD on the iFi Uno** is available through Direct USB on Android. Thanks @marunchuan.
- **DSD on network drives** lets you add mono and stereo DSF and uncompressed DFF songs to your Library from SMB and WebDAV folders. Thanks @marunchuan.
- **Restore a backup while setting up**: The first page of setup can now restore a backup, so a new phone or computer starts with your settings, playlists and more. You still choose its download folder, and the tutorial is skipped.
- **Choose other lyrics while a song plays**: When the lyrics are wrong or out of time, open the lyrics menu in the player and choose *Choose lyrics*. It lists what each lyrics provider has, and the one you pick is saved with the song. You are asked before lyrics the song already has are replaced.
- **Get your queue back**: When you play something else, the queue you had is kept, also after a restart. Choose *Previous queue* in the Up Next menu to continue where it stood, and choose it again to return. The same menu can now clear what comes next, and *Undo* puts those songs back in their places.
- **Play what you hear most**: In Listening statistics and on your profile, tap a top song to play it with the ones after it, or an artist to open their page. *Play* and *Save as playlist* take the whole list, also on the last page of your Rewind. The statistics also show how often you played each song.
- **An equalizer setting for each output**: On Android and iOS, choose *Use this for* your headphones, car or speaker on the Equalizer page, and that output keeps its own setting. It comes back by itself whenever you listen there, and every other output stays on the general one.
- **Edit details and find lyrics for several songs at once**: Select songs in the Library and choose *Edit details* to change the artist, album, genre, cover and more on all of them. Only the fields you change are saved. *Find lyrics* looks up lyrics for the selected songs that have none and leaves the others alone.
- **Missing songs of one album**: The page of an incomplete album in your Library says how many songs are missing and offers *Download missing songs* for that album only. It is also in the menu you get when you hold or right-click the album, and the Albums page offers it for every incomplete album while its *Incomplete* filter is on.
- **Download songs again when their files are gone**: Select songs whose file no longer exists and choose *Download again*, or start from *Cleanup Missing Files* in the Library settings, which now asks whether to download the songs again or remove them. Songs without a reliable match online stay in your Library, and a finished download replaces the old entry.
- **Queue a whole playlist**: *Play next* and *Add to queue* are in the menu of a playlist, Loved and your Wishlist, and a message says how many songs without a file were skipped. Playlist files in your Library folders have them too, along with *Shuffle*, *Save as playlist*, which makes your own copy, and the usual song menu.
- **Playlists in your own order**: The Playlists page of the Library has a sort button of its own. Choose *Custom Order* to drag your playlists into place. New playlists go to the top, and the sidebar on a computer follows the same order.
- **Drag songs onto a playlist**: On a computer, drag a song from a list to a playlist in the sidebar to add it. Dragging a selected song brings the whole selection.

### Improved

- **The app answers your touch**: In the Material style, buttons, rows and chips give a little under a press, the player grows out of the mini player while the page behind steps back, a sheet that opens over another one stacks on it, a sheet's handle bends with the drag, and counts roll when they change.
- **Material on tablets and computers**: The Material style is laid out for large screens instead of stretching the phone's pages. Settings shows its categories beside the page on tablets, Now Playing on a computer rests in two panes, wide panes set rows side by side, and selecting songs on a computer shows one line of actions above the player bar.
- **A smaller player on a computer**: In the Material style, the wide bar under every page is now a small card that floats over the page with the cover, the song, previous, play and next. Rest the mouse on it and it opens to shuffle, repeat, lyrics, Up Next and the volume, while play stays where it was. When you scroll down it shrinks to the song and play. The mini player, *Devices*, *Downloads*, *Cast to TV* and *Dismiss* are in its *More* menu, and *Downloads* and *Cast* also show on the card while something downloads or plays on a TV.
- **A Home full of covers on a computer**: In the Material style, Home on a computer now has your greeting and shortcuts on one line, and right under it *Top Picks for You*, one row with your mixes, Loved and albums from your Library. Every row fills the window with whole covers at any width, and a row with only a few items shows them as wide cards. Quick play lists up to 16 songs with their lengths. Rest the mouse on a cover to play it, right-click a song or a cover for its menu, and move between them with the arrow keys. *Continue listening* shows only while nothing is in the player. What you hid or moved in *Edit Home* stays as you left it, and *Top Picks for You* takes the place of *Mixes for you* there.
- **Scroll bars out of the way on a computer**: Pages no longer show a scroll bar at their side while you scroll. Move the mouse to that edge and it comes out, ready to drag. The Library's bar now looks the same as on other pages, and names the letter or month in a small label while you drag it.
- **Your playlists' covers in the sidebar**: In the Material style on a computer, the sidebar is now one rounded panel beside the page, and your playlists show their covers there, also when it is narrow. Rest the mouse on a cover to read its name, or right-click it to play or shuffle the playlist, open it, rename it, pin it to Home or delete it. A ring marks the playlist this computer is playing.
- **No separate title bar on Windows and Linux**: The page now reaches the top edge of the window, and minimize, maximize and close sit in the page's own top row in both styles. Drag an empty part of that row to move the window, double-click it to maximize, or right-click it for the window's menu. On Windows 11, resting the mouse on maximize still shows the window layouts. On Linux the row shows the buttons your desktop shows on its other windows, so only close on a GNOME desktop left at its defaults. A window manager that cannot do without its own bar keeps it, and starting the app with `MORNYE_TITLE_BAR=system` brings that bar back on any Linux desktop.
- **Clearer empty pages and errors**: In the Material style, a page with nothing to show, a failed load or a network problem now has a short title, the reason and what you can do about it.
- **One look for prompts**: In the Material style, update, announcement, confirmation and progress prompts share one design, and the update prompt opens as a sheet from the bottom on phones.
- **Menus made for a phone**: In the Material style on a phone, the "More" menu of an album, playlist, podcast, radio or audiobook page, the menu of the queue, and the menu you get by holding an item now open as a sheet from the bottom of the screen, like the song options. Before, they opened as a small box at the button, the way a computer's menu does. Tablets and computers keep the menu at the button.
- **Every Interface size**: Material pages keep their layout at every *Interface size*, from the smallest to the largest.
- **A new Radio tab**: On a phone or tablet, live radio now opens as a tuner, with the station's logo in the middle, the song on air under it and a dial you can turn. Swipe to the next station, and while radio plays it tunes in by itself. On a computer, stations, podcasts and audiobooks fill the window with their logos and covers, beside a column of genres, categories or authors, and the one you listen to stands first and larger. Rest the mouse on one for its name and what you can do with it. Popular stations from your country are there from the start, a station or book without a picture shows its name on a color, and the lists no longer show technical details such as the bit rate. In the Material style on a phone, search has a button beside the title, and *Add a station* and *Add a folder* are in the *More* menu. Android TV keeps its page.
- **Radio is in the navigation from the start**: The Radio tab, with live radio, podcasts and audiobooks, is now on by default, and it is turned on once when you update. To hide it, turn off *Radio tab* in *Settings > Podcasts and audiobooks*. In the Material style, Radio also has a simpler icon.
- **The app's icon opens the sidebar**: In the Material style on a computer, the button that widens and narrows the sidebar now shows the app's icon in place of three lines, with the app's name beside it while the sidebar is wide.
- **Your profile in the sidebar**: In the Material style on a computer, Settings in the sidebar now shows your profile picture and name in place of the gear and the word *Settings*. Without a picture it shows the first letter of your name, and until you enter a name it is still called *Settings*.
- **Covers melt into the player**: The full-screen cover now turns softer little by little into the colour under the controls, without the thick band where it used to change. Animated covers end the same way, and the player in the Material style fades its cover more gently too.
- **Smoother scrolling and page changes**: Lists, the Library, Home, Settings and the player do less work while you scroll or move between pages, so they keep up better on slower phones, and a page change no longer flashes an empty frame. On Android the app also keeps pace when the screen switches its refresh rate.
- **Fewer dropouts on Direct USB**: On Android, Direct USB keeps a little more music ready for the DAC, so switching to another app is less likely to interrupt the sound.
- **Widget settings from the app**: On Android, *Settings > Appearance* opens the player widget's settings, for launchers that offer no *Edit* on the widget itself.
- **Settings search finds more**: Searching Settings now finds the conversion options, *Fine player volume*, and the lyrics text size, timing and translated line.
- **Your music right after setup**: When you choose your own folder during the first setup, the music already in it is added to your Library and scanned straight away, so you no longer have to add the folder again in *Settings > Library*. The folder's card tells you before you go on. The folder the app offers by itself is left alone.
- **The phone you choose keeps playing**: When you choose a linked phone under *Devices* on the computer, the songs, albums and playlists you play or queue on the computer now play on that phone, and the computer stays silent. Until the phone has taken the song the computer was playing, that song plays on and the player controls stay with the computer. Choose *This computer* to bring the song back. If the phone loses its connection or has not answered yet, it stays chosen, what you picked waits for it, and *Try again* or *Play here* decide where it plays; a long album or playlist goes on reaching the phone once it is back. When the computer only shows a phone because that phone started playing by itself, a song you pick on the computer still plays on the computer. The phone needs this version of Mornye.
- **Edit a phone's queue from the computer**: While the computer shows the music playing on a linked phone, dragging songs in its queue, removing them and *Clear* now change the queue on the phone, and *Clear* takes every upcoming song at once, also those further down than the computer lists. The phone confirms each change, and the computer says so when the phone's queue changed meanwhile or the phone has not answered yet. With a phone that runs an older Mornye the queue shows without these controls.
- **Subsonic apps keep to your music**: A key made for a Subsonic app in Mornye Link now reaches the Library, playback, playlists and loved songs only. It can no longer use what is meant for the Mornye app on your phone, such as controlling the player, sending songs or syncing settings.
- **Clear words when a device says no**: When the other device in Mornye Link has not allowed something, such as controlling its player or changing its files, your phone now says what is not allowed and where to allow it, instead of saying the device could not be reached. A device that needs an update still says so.
- **Mornye Link transfers ride out a dropped connection**: When the connection between your phone and computer drops, a transfer now says *Waiting for connection* and carries on by itself when they reconnect within a few minutes, instead of failing at once. A transfer that still fails, or a song in it, gets a *Retry* button that copies only the songs that did not arrive, never the ones already saved. A transfer the phone finished while the computer could not hear it now ends as finished on the computer too, and a full disk now says *Not enough storage*. Songs a phone sends wait only when both devices have this version; with an older one they fail as before and Retry starts them again.
- **Songs saved from your computer pick up where they stopped**: When saving a song from your computer to your phone is cut off, the phone keeps what already arrived and the next try, or *Retry*, fetches only the rest. If the song changed on the computer in the meantime, it starts over, so a saved song is never pieced together from two versions. This needs this version on the computer too.
- **Songs sent from your phone to your computer pick up where they stopped**: When copying a song from your phone to your computer is cut off, the computer keeps what already arrived and the next try, or *Retry*, sends only the rest. A song that changed on the phone in the meantime starts over. A computer that runs out of room now says *Not enough storage* instead of a plain failure. This needs this version on both devices.
- **Covers use far less data**: A cover from the web is now downloaded at the size it is shown instead of always in full. Lists and shelves fill in sooner, and many more covers fit in the cover cache, so they are not downloaded again as often. A page shows the small cover at once and sharpens it when the larger one arrives. The full picture is still loaded when you open the cover, and downloaded songs keep their full cover.
- **Home with a server that is off**: When many of the songs you played are on a server or drive that cannot be reached, Home now opens with far less work.
- **Large Libraries keep up while you scroll**: Further down in Albums and Singles, and in Songs sorted by artist, album, release date and most other orders, the next entries now arrive almost at once. The whole Library was sorted again for every page before.
- **Searching albums in a large Library**: Finding an album by name in the Library now reads only the albums that match, not every album you have.
- **Songs on a NAS show up sooner**: Reading the tags and cover of a song on a network folder now takes about half as many requests or fewer, which you notice most with large covers and a slow connection.
- **Long lists from extensions**: A long playlist or album from an extension now takes much less work to open, which helps most on slower phones.
- **Long playlists start at once**: A song you tap in a playlist, Loved or an album now starts right away, however long the list is, and the other songs join the queue behind it. Mornye used to look for the file of every song first.
- **Large playlists open faster**: Opening a long playlist or the Wishlist no longer slows down with the number of songs you have downloaded.
- **Large windows on a computer keep up**: Covers stay ready when you scroll back in a large window instead of loading again, dragging the scroll bar through a large genre or mix no longer stalls, and resizing a window that shows a list of songs takes less work.
- **Simplified Chinese**: The translation now also covers smart playlists, podcast transcripts, automatic backup and the other features added in 5.5.5. Thanks @sige1991.
- **Spanish** now covers 30 more messages in Home, Search, setup, playlist imports and Mornye Link. Thanks @odlanyer666.
- **The window opens where you left it**: On a computer, Mornye remembers the size of its window and whether it was maximized, and also its place on the screen where the system allows it. If that screen is gone, the window opens at its usual size.
- **Backups hold more of your app**: They now also keep the theme, the equalizer with your own presets, lyrics timing, songs with their own speed, how far you are in podcasts and audiobooks, and audiobook bookmarks. Restoring never moves an episode or book back from a later place. Custom font files are not included.
- **Notifications open what they are about**: Tapping a download notification now opens your downloads, and tapping one about new episodes opens the show, or the list of new episodes when several shows have them.
- **Podcasts told in order**: Mornye now remembers the episode order you choose for each show, and Play follows it: with *Oldest first* it goes on with the episode after the last one you finished. Shows made to be heard in order start with *Oldest first*.
- **Rename a radio station**: The menu of a saved or recently played station now has *Rename station*.
- **Hi-Res check for Apple Lossless**: *Hi-Res Authenticity* now also reads ALAC songs in M4A files, one at a time or several at once. If you let Mornye replace fake Hi-Res downloads, that check covers ALAC too.
- **A Wishlist that notices what you have**: *Finish your collection* on Home counts only the Wishlist songs that are not in your Library yet. When some are, the Wishlist's menu offers *Remove songs you have*, which asks first and leaves your files alone.
- **Sheets over the keyboard**: A tall sheet with a text field, such as *Speed and pitch*, no longer slides up over the clock and the status icons while you type.

### Fixed

- **An update kept downloading after Cancel**: On a tablet or a computer, closing the update prompt during a download now stops the download. Before, it went on unseen, and on Android the installer opened anyway.
- **Getting around with a TV remote**: On Android TV, the arrows now leave a text field, and the keyboard opens when you press OK on it. Hold OK on a song, album or playlist for what a long press does on a phone. Album covers, folders, artist names and section titles that only answered a touch can be selected, and Left leads back to the side menu.
- **Artists and album details in the Library**: Artists are grouped by album artist again, and *Artist grouping* in Settings lets you choose the track artist or every credited artist instead. An album shows the right number of songs and minutes, and one whose songs differ in quality says *Mixed quality* and lists them when tapped.
- **Seeking in E-AC-3 and AC-4 files**: On Android, seeking works again in local songs in these two formats.
- **Missing cover on the lock screen**: Some downloaded songs had no cover in the notification and on the lock screen, although the app showed one. They have it now.
- **Safer downloads from extensions**: A download extension can now only name the audio format of its file. Before, what it sent could also change what the app's audio converter did.
- **Links from extension buttons**: A button in an extension's settings now opens secure web pages only, not files or other apps.
- **Safer extension updates**: The Store refuses a package that belongs to another extension than the one you chose. Extension lists and packages now always come over a secure connection, also when *Network Compatibility Mode* is on.
- **Phone and computer check each other in Mornye Link**: Your phone now makes sure that it talks to the computer it was paired with each time it loads that computer's songs and covers. It follows the computer to a new address only after the same check.
- **Safer pairing with a PIN**: Someone on the same network can no longer work out the PIN from what your phone and the other device send each other, or pair in between them. You pair as before: the other device shows six digits and you type them on your phone. Both devices need this version to pair, and devices you already paired stay paired.
- **Safer pairing without a PIN**: When your phone asks a computer to pair, both now show the same six digits. Compare them, then choose *Codes match* on the phone and *Allow* on the computer. Before, both could show the same code while someone on the network was in between. A computer that trusts the network shows no code, so your phone now asks you before it pairs with one. Both devices need this version.
- **Covers for paired devices**: In Mornye Link, a paired device now gets pictures only when it asks for a cover, and a download it starts on the computer can use a cover from the web only.
- **Download folders**: An artist, album or playlist name made of dots and underscores no longer puts a download outside your download folder.
- **Audiobooks and episodes play in order**: With shuffle left on for your music, a book or a row of episodes now plays from front to back. Before, its files were mixed up.
- **Start over and marks that stay**: *Start over* now begins a book at its first minute, and a book or episode you mark as finished or played, or take the mark from, keeps it while it is loaded in the player. A book marked as finished while it plays also pauses.
- **Next and Previous**: With *Repeat all* on, Next on the last song goes to the first. Previous pressed right after opening the app now starts the song from the beginning, not from where you left off.
- **Volume and sleep timer with a paired device**: While another device plays in the computer's place, the speaker button, the mouse wheel and the volume keys now change that device's volume, as the slider does. The sleep timer, which only stops the device you hold, is no longer offered meanwhile.
- **Sleep timer clock**: The time a sleep timer ends follows your device's 24-hour setting.
- **Play next in the computer's queue**: Choosing *Play next* from a song's menu puts it right after the playing song, also when the song changed while the menu was open.
- **Sharing a romanized lyrics line**: Holding a line shown in Latin letters now opens the lyrics card with that line chosen.
- **The seek bar has a name**: Screen readers now say that the player's seek bar is the playback position, and the show or author under the title can be opened with the keyboard.
- **Podcast downloads**: The Downloads page of Podcasts marks the episode that plays and pauses it with a tap, and its menu knows which episodes you have played. *Remove download* in an episode's menu asks first, and episodes under Continue listening show at once when they are downloaded or removed.
- **Podcast pages**: Episodes that a refresh finds while a show is open are marked as new, unfollowing a show no longer leaves its page empty, and pulling to refresh the new episodes says when a show could not be reached.
- **Small things in Radio and Audiobooks**: Refreshing Radio replaces a country code with the country's name, the audiobook search stays while it still has text, and a length of exactly one hour reads "1 h", not "1 h 0 min".
- **Country names in Radio**: Countries now read "United States" or "Netherlands" instead of a formal name such as "The United States Of America", which cut off the genre beside it.
- **Equalizer**: On a computer, *Share preset* now saves the preset or filter list as a file where you choose; on Linux it only failed before. The number of bands and the messages about settings that could not be read or saved now follow the app's language.
- **Gray circle beside the play button**: With the mouse on the play button of a song card in the Library, a gray circle showed off-center behind it. Now the button itself changes shade.
- **Black and white covers with one colour**: A cover that is mostly black and white with one colour, such as a gray photo with red in it, now gives the player and album pages that colour. Before, the gray counted as blue, so a small bluish logo could turn everything blue.
- **Covers of songs on a NAS**: Large covers stored inside songs on a NAS, up to 16 MiB, now show in the Library, and covers that an earlier scan on Android saved at full size are made again in a size the Library can show.
- **Audiobook folders with a % in a name**: A file or folder with a percent sign in its name, such as "100% Wolf.m4b", no longer stops the scan of the whole audiobook folder or loses its cover, and such a folder can be added again.
- **Audiobook titles and covers**: A book in a single file keeps its whole title when the name has a dot, such as "Dr. Jekyll and Mr. Hyde". A *cover.jpg* you put beside a book that is already listed now becomes its cover on the next scan. When your saved servers can't be read, choosing an audiobook folder says so and offers *Retry*, instead of saying you have none.
- **Library folders with a % in a name**: On Android, a music folder with a percent sign in its name now shows its own name instead of "Music" or a long address, and a downloaded song with one in its file name is found again after you move or rename it.
- **Automatic lyrics translation**: Turning on *Translate automatically*, or entering the key it needs, now translates the song that is playing too. A translation cut off because you skipped the song is tried again when you come back to it.
- **Lyrics timing on the lock screen**: Changing the timing of a song's lyrics in the player now moves the line on the lock screen, the notification and the widget at once, not only from the next song.
- **Names of lyrics extensions**: In the order of lyrics sources, an extension you have turned off now shows its name instead of an internal one.
- **Choosing the computer while playing together**: While *Play together* runs, choosing the computer in the *Devices* list now ends it and leaves the music there. Before, the row did nothing.
- **Mornye Link says when something fails**: Pairing with a PIN no longer spins forever when the pairing can't be saved, and stopping a file change that doesn't reach the computer now tells you.
- **Phones and unnamed devices in Mornye Link**: When another phone shares its music, *Playing on* and transfers show a phone instead of a computer, and a device without a name reads "Unnamed device" instead of a code.
- **Control-click on a Mac**: In the Material style, Control-clicking a song or album opens its menu only. Before, letting go also played the song or opened the page.
- **Arrow keys in long menus**: On a computer, moving through a menu taller than the window with the arrow keys now scrolls it along.
- **Small fixes in menus and lists**: With animations turned off, a menu checks the chosen row again. The add buttons of suggested songs follow a change between light and dark. Moving a provider in a priority list and moving it back no longer asks to discard changes.
- **Player widget after a restart**: On Android, the player widget shows *Play* when the app is no longer running, instead of *Pause* for a song that is not playing.
- **Paused music starting by itself on Android**: When Android restarted its media service, a paused song could begin to play on its own. It now stays paused, and Play continues from the same place.
- **Next song starting after a delete**: Deleting the current song from your device while it was paused made the next song play. It now waits for you to press Play.
- **Controls hiding under the lyrics menu**: The player's controls no longer hide while the lyrics menu is open because a translation just finished.
- **The playing song on Mornye album pages**: On an album or playlist page in the Mornye style, the song that plays now shows small moving bars. Before, nothing marked it there.
- **Mornye Link dropping right after it connects**: On Android, the app no longer closes when the connection to another device ends within a moment of starting.
- **Covers of imported playlists**: A playlist imported from a CSV file keeps its covers, a playlist entry gets its cover once the song is downloaded, and a song with an empty thumbnail uses the cover inside its file. *Settings > Storage & Cache* can restore covers that are still missing, from your downloads or from a CSV file.
- **One cover for each playlist**: A playlist now shows its first song's cover everywhere. Before, its tile in the Library could change to another cover after you opened it, a playlist you had emptied kept its old one, and a playlist found in the Library search could show none.
- **Menu rows cut short**: A menu behind a "More" button widens to its longest row, so a long row such as "Save queue as playlist" is no longer cut off with dots.
- **More rows below in Mornye menus**: A menu too long for the screen now fades at its edge, so rows such as *Sleep timer* further down are not missed.
- **Lines between songs in Mornye**: The thin line under a song now starts right under its title. On album, playlist and search pages it started a little further to the right.
- **Blue arrows in Mornye lists**: The arrow at the end of an artist, genre, profile or match row is gray again, like the arrows on every other page.
- **Write lyrics hard to read in Mornye**: On a song without lyrics, the *Write lyrics* button was dark blue on the player's colours. It is now white like the other controls.
- **Installing extensions**: The Store no longer asks you to turn on an extension that is on already, an extension waiting for another install shows that it is busy, and a repository that could not be removed says why.
- **Extension settings**: A number typed with a decimal comma, such as 1,5, is now kept, text in a number field is refused with a message instead of clearing the setting, and a value that could not be saved says so.
- **Settings search**: Searching Settings no longer lists options that your device or the chosen style does not have.
- **A lighter strip in Settings**: In the Material style on computers and tablets, the list of categories no longer stands out as a lighter strip between the navigation and the page. The whole window has one color.
- **Dates and counts**: "1 day ago", "1 week ago" and "1 error" now read right, the date of a folder's last scan follows your language, and an extension updated late yesterday no longer says "Today".
- **Pages left in English**: The Donate page, the "Recommended" mark in the download service picker, the AutoMix duration and the messages about a folder iOS cannot use are now translated.
- **Blanks in translations**: In Portuguese, the exclusive output setting on a Mac shows its name again instead of an empty line, and a few titles in other languages no longer have an extra space or line.
- **Keyboard shortcuts on a computer**: While you set a shortcut, Tab now reaches the buttons and Enter or Space presses them, and the Mac's View menu shows the key of every page.
- **Messages hidden behind a dialog**: When an announcement's link or the download folder picker cannot open, the message now shows in the dialog instead of behind it.
- **Error messages in plain words**: An error now says only what went wrong, such as "Android could not play this audio.", in messages, notifications and on the Logs page. Before, some came with internal text such as "PlatformException(...)" and codes. Logs you copy or share still carry the codes, in brackets, for bug reports.
- **Adding a repository on Linux**: When the system keyring cannot be opened, as can happen in the Flatpak, the page now says so and names the setting that lets extensions work without a keyring. Before, it only showed "secret_password_lookupv_sync: user interaction failed".
- **Wrong "Rate limited" errors**: An error that only has the digits 429 inside an ID or a longer number is no longer shown as "Rate limited".
- **Preview updates**: If you use a preview version, the app now offers the next preview of the same version too.
- **Backups leaving choices out**: A backup now also holds what you pinned to Home, your keyboard shortcuts on a computer and the song order you chose for albums and playlists. Shortcuts return only on the same kind of computer.
- **Long menus on a computer**: A menu or right-click menu too long for the window shows its scroll bar again, so it is clear there is more below.
- **Selecting a server song by its cover**: Holding the cover of a song that is only on your server now starts a selection, as holding the rest of the row does. Before, it only showed the "server only" label.
- **Edited songs in the Library**: After you edit a song's details, re-enrich it from its page or undo that, the Library shows the new title, artist, album and other details at once. Before, a song from a scanned folder kept its old ones until the next scan.
- **Details you clear stay cleared**: When you empty a detail of a downloaded song, such as its genre or track number, it no longer comes back when you open the song again.
- **Smaller fixes in the metadata editor**: Auto-fill no longer empties a genre, label or copyright it had already found, Save works again after you remove a cover you had just picked and resized, and the button to embed lyrics comes back when you swipe to another song during a save to your server.
- **Downloads to a server you removed or renamed**: When you remove the server your downloads were saved to, new downloads are saved on this device again and the app says so. Before, every one of them failed. After a rename, the download folder shows the new name.
- **Saving offline twice**: If you choose to save songs offline while another save is still running, the app now says that these songs were not added. Before, it only showed the progress of the first save.
- **Streaming quality of a paired computer**: If your choice could not be saved, the app says so and shows the quality still in use. Before, it looked saved.
- **Selecting in the Library**: The bar for selected songs comes back when you leave the question before a conversion, and cancelling "Delete playlist" from a playlist's menu no longer leaves the playlist selected.
- **Stopping a long job**: When you stop deleting songs or duplicates, the songs that were left alone no longer count as failed. Stopping a Hi-Res check of several songs ends it with the results so far instead of a spinner that never stops.
- **Quality of duplicate copies**: Duplicate copies in MP3 and other lossy formats show their real bitrate instead of "0k", and a copy without format details no longer shows an empty badge.
- **Pause with nothing to pause**: The Pause button of the download queue is hidden once only failed or stopped downloads are left.
- **Download notifications on iPhone**: With several downloads at once, the notification shows their number in the app's language instead of "Downloading 3 downloads" in English.
- **The list of failed downloads**: The exported file no longer gives a Spotify link that cannot work for songs from other sources.
- **Copying to a player or SD card**: The notification says the transfer failed only when no song could be copied. The number of failed songs is still shown.
- **Concerts on a computer**: The "Add to Calendar" button no longer appears on a computer, where it could only end in an error.
- **Removing songs from Loved or Wishlist**: With songs selected in Loved or Wishlist, the action now reads "Remove from Loved" or "Remove from Wishlist". Before, it said "Remove from folder".
- **Long titles on a Mornye phone**: A tab or page title too long for its line now shrinks, and takes a second line on a page that opens as a sheet, before it is cut off with dots.
- **Numbers kept with their units**: In the audio comparison, a value such as "96 kHz" no longer breaks onto two lines between the number and its unit.
- **Choices that were forgotten**: The app now remembers, after a restart, the cover size you set in the Library by pinching or with Ctrl or Cmd and the wheel, the country of Radio's popular stations, the order of your audiobooks, and whether the computer's mini player shows lyrics.
- **A greeting that keeps the time**: Home left open for hours now moves on from its morning greeting to the afternoon, evening and night ones.
- **Songs without a track number**: In an album, a song whose track number is missing no longer shows 0.
- **Select All in a playlist search**: With playlists selected in the Library, *Select All* now takes only the playlists your search shows, and Download and Delete leave the hidden ones alone. Before, it also selected the ones you could not see.
- **Album pages that kept old songs**: An album of local songs that is open now follows a song you delete, rename or convert. Before, opened from the player or an artist, it listed the old song until you left the page.
- **Closing the Library search**: In the Mornye style on a phone, closing the search field now brings the whole Library back. Before, the page stayed filtered with no field to clear.
- **Sorting search results on a phone**: *Sort* now also orders the artists, albums and playlists found, not only the songs.
- **Downloading songs you selected**: Songs selected in an online playlist now go into that playlist's folder and start from its own service, as *Download All* does. In the Wishlist, songs you already have are skipped and the app asks for the quality when you want it to. *Add to playlist* suggests the playlist's real name.
- **Albums without songs**: An online album that comes back empty now says that no tracks were found and offers Retry. Before, the page stayed blank.
- **Home follows the date**: Home left open past midnight, or opened again the next morning, now shows the new day's Top Picks, recommendations, Quick play and albums, and *finished today* counts only today's downloads.
- **Choosing the download folder again on a computer**: When a download fails because its folder can't be used, *Re-select folder* now opens the folder picker on a computer and retries the download. Before, the button did nothing.
- **Rewind pictures on Linux**: Sharing a Rewind card or slide now asks where to save the picture, since Linux can't share one. Before, it failed.
- **Selecting albums on an artist's page**: *Select All* now takes the albums under Releases too, and Download includes them. Albums that come without a song count no longer read "0 tracks".
- **Short listening times**: Listening statistics show seconds for an artist or song played for less than a minute, instead of "0 min".
- **Dates and messages in your language**: The release date under an album follows the order your language uses, and a date with only a year no longer shows zeros. A few English words left in other languages are translated, and some raw error texts now say what went wrong.
- **Album length in your language**: The playing time of a local or downloaded album now follows the app's language.
- **A shortcut that did nothing**: In the Mornye style on a computer, where the sidebar always shows, *Keyboard shortcuts* no longer lists the one for hiding it.
- **Connection errors in your language**: When a page cannot connect or takes too long to answer, the message now says so in the app's language. Before it was in English, and at times read *context deadline exceeded*.
- **Covers that have not loaded**: On a slow connection or offline, songs in playlists, search results, downloads and release lists show a music note until their cover arrives. Before, the space stayed empty.
- **Long album names on an artist's page**: The second line of a long name shows whole again under its cover, also with larger text. Before, its lower part was cut off.
- **Search filters in your language**: Songs, Albums, Artists and Playlists above the search results follow the app's language, whatever language the extension uses.
- **Large text on the Search page**: The names under the covers of an extension's shelves fit when your device uses large text. Before, they ran into the next section.
- **Search results that jumped**: The placeholders shown while a search loads now stand where the results appear. Before, everything moved down once the results came.
- **Songs from a server in the Library**: In the Mornye style on a phone or tablet, the line under a song shows in full whether it is kept on the server, this device or both, and leaves out the time it was added.
- **Uneven Settings rows**: In the Mornye style, the notes beside switches have the same size as the notes on other rows, and the profile card's arrow lines up with the ones below it. The equalizer writes 1k instead of 1.0k.
- **Playlist and song titles at the top**: In the Mornye style on a phone or tablet, a playlist in the Library no longer shows its name twice, and a song's page shows the name at the top as soon as the large one has scrolled away.
- **Search out of line**: In the Mornye style, Recent and the shelves of the Search page start on the same line as the page's title and field, and recent items show their icon while a cover loads instead of a blank space.
- **Preview of the Mornye style**: The small preview in Appearance shows the tab icons the style really uses.
- **Headings on Search**: In the Material style, the headings of the Search page start on the same line as its title, as they do on Home and Radio.
- **Albums of an artist in the Library**: In the Material style on a phone or tablet, an artist's albums line up with the buttons above them and look like the albums of the Library's Albums page.
- **Name of a paired phone in Folders**: On a computer, the songs of a phone paired with Mornye Link are listed in Folders under the phone's name instead of a long code.
- **Whole hours on the profile**: Listening time of exactly two hours reads "2 h" instead of "2.0 h".
- **Uneven choices in Settings**: Choices side by side keep the same height when one of them has a long name, and its icon stays next to the name.
- **Paired phones shown as computers**: Network storage and Local Library draw a phone paired with Mornye Link as a phone, and the buttons at the top of Network storage look like those of other pages in the Material style.
- **Empty log**: The hint shown while the log is empty keeps a margin from the edges of its box.
- **Choices that blended in**: In the Material style, options you have not picked, filter chips and text fields stand out from the box, sheet or dialog behind them. In the Mornye style, progress lines show their track in boxes too.
- **Fields in the metadata editor**: In the Material style, the title, artist, album and other fields are rounded boxes like the choices above them, with their names on top.
- **Buttons in forms**: In the Material style on a phone, the ListenBrainz, lyrics language and AI translation forms show their buttons across the full width, like the other sheets.
- **Linux and Windows startup** now recovers from a damaged settings file instead of opening a black window. Mornye keeps the damaged file, loads the default settings and leaves your Library, history and playlists intact. Thanks @odlanyer666.
- **Share a song title to Mornye**: On Android, text without a link that you share to Mornye, such as a title and artist, is now searched for. Before, nothing happened.
- **New episodes while the app stays open**: Followed podcasts are checked again every three hours, also when you never leave the app, as on a computer.
- **Songs kept on your phone wait for Wi-Fi**: When downloads are set to Wi-Fi only, *Keep on this phone* in Mornye Link no longer copies songs over mobile data. It goes on when Wi-Fi is back.
- **Feature request in About** opens the form for ideas instead of the list of all forms.

## [5.5.5] - 2026-12-19

### Added

- **Automatic backups to a folder you choose**: Turn on *Back up automatically* on the Backup page and pick a folder. Mornye saves a backup there daily or weekly when you open the app, keeps the newest 3 and leaves every other file in the folder alone. A folder outside the app keeps your backups when the app is removed or reinstalled. The page shows when the last backup was saved, or why it failed.
- **Transcripts for podcasts and audiobooks**: Episodes and books now have a *Transcript* in the player, where songs have lyrics. Mornye uses the subtitles a show publishes in its feed or an SRT, VTT or LRC file beside the audio, and *Import Subtitles* opens one of your own. When there are none, *Transcribe on Device* writes them with the Whisper speech model, an optional 60 MB download, and the audio stays on your device. Timed lines light up as they are spoken, and your AI translation service can translate a transcript and show it beside the original. The round button over the text, where the lyrics options sit for songs, holds translation, chapters, text size and timing.
- **Speed and pitch for each song**: Turn on *Remember for this song* in Speed and pitch and that song plays at its own speed and pitch every time it starts, while other songs keep the usual ones. A pin beside the speed in the player shows a song that has its own. Podcasts and audiobooks get the same switch for a whole show or book.
- **Albums play straight through with AutoMix**: When the next song is the next track of the same album, AutoMix leaves it unmixed and it follows the way the album was made, without a gap when *Gapless playback* is on. Other songs still mix. Turn off *Play albums straight through* in the AutoMix settings to mix albums too.
- **See a cover up close**: Tap the cover on an album, playlist or song page, or choose *View Cover* in the playing song's menu, to see the artwork full screen at the largest size Mornye can get. Pinch, double-tap or use the mouse wheel to zoom in, drag to look around, and save or share the picture. Swipe down on a phone, or press Esc or click beside the picture on a computer, to close it.
- **Search your Library by lyrics**: Type a line you remember in the Library's search and the songs whose saved lyrics contain it show up with the other results. The first search reads every song's lyrics once, which can take a while.
- **Playlist files from your Library folders**: M3U and M3U8 playlists kept in a Library folder now show under Playlists and play like any other playlist. The playlist page counts the songs it names that the Library does not have.
- **Folder playlists stay in sync**: A playlist made from a Library folder now adds and removes songs to match the folder each time your Library is scanned.
- **A see-through player widget on Android**: The home screen widget's settings have a *Transparency* slider. The wallpaper shows through the widget's background while the cover, the text and the buttons stay solid, and a fine edge line keeps its shape. Hold the widget and choose its settings or edit button to set it; *Light* suits a bright wallpaper, *Dark* and *Artwork colors* a dark one. A small widget that its cover fills shows the wallpaper only while a song has no cover.
- **Player widget in more sizes on Android**: The home screen widget now goes down to one cell and one row, and up to 4 by 4. One cell is the cover with a play button, and one row is a strip with the title. Most sizes show how far the song has played, and at 4 by 4 the widget adds shuffle, repeat, the Loved star, the file's quality and the next song. A widget one column wide and several rows tall shows a square cover instead of a stretched layout. Thanks @Ironmasko.
- **Lyrics timing for each audio output**: On a phone, the lyrics timing for all songs is now kept for each output, so a car or Bluetooth speaker whose sound arrives late keeps its own delay while the phone's speaker stays in sync. Mornye switches when the output changes, and *Settings > Lyrics* lists the outputs that have their own timing.
- **Romanization or translation on the lock screen**: Under *Lyrics on lock screen* in Lyrics settings, *Preferred lyrics* shows each line's romanization or translation saved in the song or its lyrics file instead of the original. Lines without one stay in the original, and the notification and the widget follow the same choice. Thanks @nousernameavailable1.
- **Fine player volume on phones**: Turn on *Fine player volume* in Playback settings to set Mornye's own volume in 1% steps. The phone's buttons still change the system volume, and Direct USB keeps using the DAC's volume.
- **One source for the whole Library**: The source you pick in Filters (all sources, on this device, Downloaded or Local) now applies to the whole Library. Pick it on Songs or Albums, and Albums, Artists and the Library's search show the same music until you change it or close the app. With two or more Library folders, each folder is a choice too, so you can browse one folder on its own. Artists and search results say which source is showing, with *Show all* to go back.
- **Full Liquid Glass on Mornye phones**: Turn on *Full Liquid Glass* in Appearance and the tab bar and the mini player bend the page behind them like a lens, on phones whose graphics support it. It is off until you turn it on.
- **Choose the tags of new downloads**: Under *Tags to include in new downloads* in the Metadata settings, turn off the comment, genre, composer, label, copyright, ISRC or UPC to leave them out of the songs you download.
- **Streaming quality for Wi-Fi and mobile data**: Each music server connection, a computer paired over Link included, can stream at its own quality on Wi-Fi and on mobile data, from *Original* down to 96 kbps. Below Original, lossless songs and songs above the limit are converted while they play; songs already within the limit play as they are. A computer running Mornye keeps recent converted songs for a while, so you can skip around in them. Thanks @BartolomeoRusso9.
- **Pair a phone with your computer without a PIN**: When a phone asks to pair, the computer asks whether to allow it, and one click on *Allow* pairs them. To skip the question at home, turn on *Trust this network* in *Settings > Mornye on your phone*, and phones on that network pair at once. Pairing with a PIN still works. Thanks @BartolomeoRusso9.
- **Smaller song copies over Link**: Turn on *Send smaller copies of lossless songs* on the Link page and the FLAC, ALAC, WAV and AIFF songs a computer plays from your phone travel as AAC copies of about a quarter of the size, which use less data and space at a small cost in quality. Songs you send to the computer to keep stay lossless, and turning the option off brings the lossless songs back. Thanks @BartolomeoRusso9.
- **Your computer's downloads on your phone**: On the Link page, turn on *Save downloads from* your computer and the phone copies every download it does not have yet, at once and each time it connects. This can take a lot of storage, and turning it off keeps the songs already saved. On the computer, right-click a finished download to send it to your phone. Updates from the computer can bring lyric changes along with tag changes when you turn on *Compare embedded lyrics too*.
- **Keyboard shortcuts and global hotkeys on a computer**: In *Settings > Keyboard Shortcuts*, change Mornye's shortcuts and add global hotkeys that work while Mornye is minimized or another app is in front: play and pause, next, previous, volume, lyrics, shuffle and repeat. A Stream Deck can press them with its Hotkey action. Turn on *Local player API* to let tools on the computer read the playing song and control playback with an access token. Global hotkeys and the API stay off until you turn them on.
- **Re-download from the right-click menu**: On a computer, right-click a song in the Library to re-download it or, for songs that are not FLAC yet, queue them as FLAC, without opening the song's page or selecting first. Thanks @juanov1308-alt.
- **Sort and resize the Songs columns on a computer**: Click a column title in the Library's Songs table to sort by it, again to reverse the order, and a third time to go back to the Library's own order. Songs then play in the order you see. Drag the line between two titles to change a column's width, and right-click the titles to fit every column or reset the widths. Mornye remembers the widths.

### Improved

- **Smoother pages and controls**: Switching tabs, going back, opening Settings, scrolling the Library and changing songs take less work, which helps most on low-end phones. In the Mornye style, the tab bar and the mini player draw their glass together, and sliders, switches and sheets are lighter to move.
- **Playing from Library search starts at once**: A song picked in the Library's search starts right away, and the rest of the Library joins the queue behind it. Shuffle, the media controls and queues from a large Library load faster too.
- **Opening an album**: The cover you tapped stays on the album's page, with its colors, until the full-size artwork arrives, instead of a blank square. Go to Album shows the page's outline until it knows the album's title, so the cover no longer jumps when the title comes in.
- **Your provider order everywhere**: Downloads, metadata, search, lyrics and Home's feeds now all follow the order in Provider Priority. An extension missing from that order is still tried, sources that only work offline come last, and when an extension leaves while its songs wait in the download queue, they follow your fallback settings.
- **Safer duplicate cleanup**: Before Duplicates deletes a copy, Mornye checks that the copy it keeps is the same recording and plays through to the end. Pairs it cannot be sure of are skipped, and you see the paths before anything is deleted.
- **Actions on many songs keep going in the background**: Converting, ReplayGain, re-enriching, moving files, deleting, checking hi-res, saving offline and uploading now keep running when you leave Mornye or the screen turns off, on Android and on iOS 26. Their progress shows in a notification on Android and in the system's progress view on iOS 26, where you can also stop the job, and a notification tells you the result. In the progress window of a conversion, ReplayGain or a file move, *Run in Background* closes the window: the job stays at the top of your Library until it ends, and tapping it opens the progress again.
- **Each artist of a shared album in Artists**: An album credited to two artists, such as "Ana & Ben" or "Ana feat. Ben", now lists Ana and Ben as separate artists in the Library, and each of them shows the album on their page. Group names such as Above & Beyond, Simon & Garfunkel or Earth, Wind & Fire stay one artist, also in the tags of new downloads, and MP3 files that list several artists keep all of them. Thanks @BartolomeoRusso9.
- **Dolby songs as loud as the rest of your music on Windows**: Songs in Dolby formats played through Windows used to come out much quieter than other music. A new *Dolby loudness* choice under *Dolby Atmos through Windows* plays them about as loud as most music, or at Dolby's quieter home theater level with the full dynamic range. Volume normalization now levels them too, and they keep Atmos with exclusive output on. Thanks @xCrypti.
- **Restoring keeps your download history**: When a backup holds download history, you can now merge it with the history already on the device instead of replacing it. Merge is the first choice: your downloads stay, and entries that are also in the backup take the backup's details. *Replace current history* works as before.
- **Previous and next on smaller player widgets**: The Android widget showed only the play button unless it was about as wide as the screen. It now carries previous, play and next at 3 by 2 and 2 by 2 cells, and at 4 by 2 on launchers with five columns. Only a widget too narrow for three buttons keeps the play button alone.
- **Audio info names the device that plays**: Audio info now shows the output in use and the volume and gain applied to the song, also when a computer sends the song to a device other than its default one.
- **Podcast links through extensions**: A show or episode link that an extension recognizes now opens in Podcasts, or on its listening page when the extension only knows that page. A shared episode comes first on its show's page, ready to play or download even when it is newer than your last refresh. When the show's feed has no matching episode, Mornye says so and offers the episode's page.
- **Link uses the home network first**: When you saved a public address for your computer, a phone now connects over the home network whenever it can and switches to the public address within seconds when you are away, instead of trying the public address first. It goes back to the home network when you come home. A public address that passes the connection straight through to the computer, such as a port forward, now works with the certificate saved at pairing. Thanks @BartolomeoRusso9.
- **Simplified Chinese**: The Simplified Chinese translation now covers almost the whole app. Thanks @sige1991.
- **Playing from a NAS during a scan**: Songs on an SMB or WebDAV share keep playing while a large scan runs, because playback now has a connection of its own. Reading from a share adjusts to how fast the network answers, and a NAS that limits sign-ins no longer refuses Mornye while it is already connected.
- **Settings opens on your settings**: Support Development moved from the top of Settings to sit beside About, and its row no longer shows the monthly goal. The goal and its percentage are still on the Support Development page.
- **Loved and playlists from Now Playing in the Material style**: The player's menu now starts with *Add to Loved* and *Add to playlist* for the playing song. Before, the Material player had no way to do either without leaving the page.

### Fixed

- **Downloads of the wrong length**: A downloaded file that runs more than 10 seconds longer or shorter than the song, such as a preview clip or another version, is now deleted, and with *Auto Fallback* on the download moves on to the next service. The player and the download history show each file's real length.
- **Freezes and crashes on some Android phones**: Mornye now draws with the older renderer on the Pixel 9a and Pixel 10 Pro with Android 17 and on some Infinix and Xiaomi phones, where it could freeze or close.
- **Queue lost after closing Mornye on iOS**: When you close Mornye from the app switcher and open it again, your queue and the last song in the mini player are back. Before, the queue was empty every time.
- **Songs keep playing while lyrics are saved on Android**: Saving online lyrics into the file of the playing song, in a folder you chose, could stop playback. The lyrics are now written without interrupting it, and a paused song gets them even after the app restarts.
- **Mac app closing by itself**: Mornye on macOS could close when the system's accessibility features asked about a part of the window that was already gone. It now leaves such parts out and sends a fresh description.
- **Discord status on Android**: Showing what you play on Discord no longer holds up the screen, so it cannot make Mornye stutter or stop responding.
- **Downloads and playback on a computer**: Songs downloaded to a network share land in their album folder on the share, downloads to FAT and exFAT drives finish, and the folder picker opens even when the last folder can no longer be reached. A song on a share that cannot be reached is skipped and stays in the queue.
- **Old MP3 tags in Cyrillic and Western European letters**: Tags saved in older text encodings now show the right letters instead of garbled ones.
- **Accents in song and album names**: Names whose files store an accent apart from its letter, as some taggers do, now show the accented letter instead of a loose mark beside it. Thanks @juanov1308-alt.
- **Symbols in the app's font**: Arrows, stars, music notes and check marks in titles and labels now match the app's font in the Material style instead of falling back to the system's. Thanks @juanov1308-alt.
- **Background work on newer Android versions**: When Android ends the time it allows for background work, Mornye now stops that work at once instead of being closed by the system.
- **Wired connections with Wi-Fi only downloads**: A computer connected by cable no longer holds downloads back while *Wi-Fi only* is on.
- **Songs sent over Link**: A song received over Link is now named and placed by the receiving device's own folder and file name settings.
- **Why a download failed**: When every service fails, the download now names the service that found the song and why it could not deliver it, such as a rate limit, instead of a "not found" from a later fallback search.
- **Download progress on time**: A download's progress no longer stalls or jumps when the list updates, and its ring takes less work to draw.
- **Downloads queued on a server over Link**: Sending songs to a paired server with *Download on* no longer fails as "Malformed track" when a song has no ISRC, genre or copyright. Thanks @BartolomeoRusso9.
- **AutoMix timing**: A mix no longer starts at the wrong moment when the playing position arrives late from the device.
- **Linux with NVIDIA drivers**: The window no longer shows broken graphics with the NVIDIA 620 driver. Mornye draws with Mesa there unless you chose a renderer yourself.
- **Covers in the Windows media controls**: The Windows media overlay now shows the cover of songs stored on the computer.
- **Secure connections on Windows**: Mornye now checks HTTPS certificates the way Windows does, so servers that Windows trusts also connect in Mornye.
- **WebDAV on Windows servers**: Uploading or editing songs whose names contain an apostrophe or a comma no longer fails on WebDAV servers that run on IIS.
- **Search and crash alerts on a computer**: On Linux with Wayland, opening an artist or album from the search results no longer freezes the search pane. Errors that Mornye recovered from no longer show up as a crash.
- **M4A songs missing from the Library**: Songs whose file still holds an empty video track or a single still frame were taken for videos and left out of a scan. They now show in the Library.
- **Comments and barcodes when converting to FLAC**: When you convert a song to FLAC, its comment now stays in the comment field, where tag editors look for it, and its UPC barcode carries over.
- **Opening the player in the Material style**: The player's opening bounce is no longer cut short after you swipe it open.
- **Songs in both your downloads and your Library**: Playback controls now act on the entry you picked when the same file is both a download and a scanned song.
- **Empty band under the lyrics in the Mornye style**: When the lyrics hide the player's controls, the lines now run to the bottom edge of the screen. They used to stop short of it and leave an empty band there, on a phone held upright or on its side.
- **Lyrics running behind the song in the Mornye style**: A lyric line now lights up as it is sung. It used to start brightening only when the line began, so it stood out about a fifth of a second late and the lyrics seemed to lag behind the music. Lines timed word by word also come into focus sooner.
- **Lyrics of the song before**: A song played on another device over Link no longer shows the lyrics file of the song that played before it. Thanks @nousernameavailable1.
- **Song endings with the New playback engine**: On Android, the last moment of a song is now kept until it has played, so a song you skip to near its end finishes properly and the next one starts.
- **Keyboard coming back in the Library**: After you hide the keyboard of the Library's search with Back, switching between list and grid or clearing the search no longer opens it again.

## [5.5.1] - 2026-12-06

### Added

- **Direct USB volume on Android**: The phone's volume buttons can now adjust a compatible USB DAC while keeping playback bit-perfect.
- **Back up your listening history and recommendations**: A backup can now include your listening statistics and what personalized autoplay, mixes and recommendations learned from your listening. Restore it on a new phone or after reinstalling and they carry on where you left off. Turn off *Listening history and recommendations* on the Backup page to leave them out.
- **Artist pictures in your Library**: Artists in the Library can show their own picture instead of one of their album covers. Mornye uses the picture from an artist's page once you have opened it. To use an image of your own, hold an artist (right-click on a computer) and choose *Choose Picture*; *Remove Picture* goes back. Turn on *Settings > Library > Find artist pictures* and Mornye also looks pictures up by name through your extensions as you browse. Only an artist with exactly the same name counts, but another artist with that name can still show up, so it is off until you turn it on.
- **A menu for the sidebar's playlists on a computer**: In the Mornye style, right-click a playlist in the sidebar to play or shuffle it, open it, rename it, pin it to Home or delete it.
- **Sleep timer on a computer**: The menu of the playing song now has *Sleep timer*. Stop playback after 15 to 60 minutes or at the end of the song, episode or chapter; while a timer runs, the menu shows when it stops.
- **Share or delete the playing song's file on a computer**: The menu of the playing song now has *Share File*, which sends the audio file itself (Windows and macOS), and *Delete Song*, which removes the file after you confirm and moves on to the next song.
- **The earlier Songs list on a computer**: In the Mornye style, turn off *Songs as a full table* in Settings > Appearance to list Songs as before 5.5: a narrower list with fewer columns instead of the striped table across the window.
- **Pure black on a computer**: In the Mornye style with the dark theme, turn on *AMOLED Dark* in Settings > Appearance for the black window and darker sidebar computers had before 5.5, instead of graphite gray.
- **Radio, Podcasts and Audiobooks in Android Auto**: With the Radio tab on, the car shows your stations, followed shows and audiobooks next to your Library. Episodes and books pick up where you stopped, and search and voice requests find them by name.
- **Download several podcast episodes at once**: On a show's page, choose Select episodes in the menu or Select on an episode, pick the episodes you want and download them all in one go.
- **Hide the status bar**: Turn on *Settings > Appearance > Hide status bar* on a phone or tablet and Mornye uses the top of the screen too. Swipe down from the top to see the clock and battery for a moment.
- **Keep Play silent with nothing queued**: When a car, headphones or the phone's media controls ask to play and there is no queue to pick up, Mornye plays your Library shuffled. If your car starts music on its own as it connects, turn off *Settings > Playback > Shuffle Library when nothing is queued*. Voice requests still play.
- **Stop the music when you clear Mornye from recent apps**: On Android, music keeps playing after you swipe Mornye away from recent apps. Turn on *Settings > Playback > Stop when cleared from recent apps* and clearing it stops playback and removes the player notification, whether a song is playing or paused. The queue is kept for Home to resume.
- **AI/ML API for lyrics translation**: AI translation of lyrics can now use AI/ML API with your own key, next to OpenAI, OpenRouter, Google Gemini and Anthropic Claude. Its model list shows only the models that can translate text. Thanks @Lookoff-AIMLAPI.
- **Word-by-word lyrics from your music server**: Lyrics from an OpenSubsonic server now light up word by word when the server has word timing. A duet line keeps every singer's words. Thanks @BartolomeoRusso9.
- **Save podcast episodes to a folder**: On a computer or an Android phone, choose an episode folder in the podcast settings. New downloads are saved there in a folder per show, named after the episode, so file managers and other apps can open them. On a computer, an episode's menu can also show its file in the folder.
- **More places to play over Link**: When the paired device can play on others too, such as its speaker, a browser tab or a cast receiver, the Devices sheet lists them all and moves the music to the one you choose. Thanks @BartolomeoRusso9.
- **Reach a Link device away from home**: On the Link page, tap *Public address* under a paired device and enter an address that starts with https://. Your phone connects through it when it is not on your home network, and the device's status then says *Connected over the internet*. Mornye checks that the address answers as the same device and otherwise stays on your home network. Thanks @BartolomeoRusso9.
- **Pair over Link without a PIN**: When the other device allows it, pairing sends it a request: check that both show the same code and approve it there instead of typing a PIN. *Use PIN instead* still pairs with a PIN. Thanks @BartolomeoRusso9.

### Improved

- **Ultra level for the SoXr resampler**: Converting to another sample rate with SoXr now offers an Ultra level (32-bit precision) between Very high and Best, and each SoXr level shows how far it suppresses unwanted sound, from 96 dB at Medium to 198 dB at Best.
- **Easier to read Settings on a computer**: In the Mornye style, each section of Settings is now a rounded gray box with a thin line between its rows, also on a pure black window. The text and switches are larger, and the page fills the window with even margins on both sides instead of leaving an empty strip on the right.
- **Album notes in the header on a computer**: In the Mornye style, an album's or a show's notes now sit in its header, just over the play buttons, in three lines that end with *MORE* when there is more to read.
- **Apple Lossless on more phones**: ALAC songs now play on Android phones that cannot decode them on their own. On iPhone, iPad and Mac, a song the system player cannot open is tried again from a temporary FLAC copy.
- **Android Auto with a large Library**: Long lists show 50 items at a time with *Show more*, so they finish loading in the car. Songs loads even when Mornye has not played anything yet, and picking a song keeps the whole album or playlist in the queue.
- **The player on an open foldable**: On the inner screen of a phone like the Galaxy Z Fold, the player now puts the cover on one side and the controls, lyrics or queue on the other, also when you hold it upright. Tablets held upright keep one column.
- **Autoplay keeps the mood**: Songs added after your queue stay closer to its genre and sound. Christmas songs follow Christmas songs, and older matches get a turn before songs that break the mood.
- **Library on phones**: In the Mornye style, the Library's list of sections now has smaller text, white icons, shorter rows and a quieter arrow, so more of it fits on screen.
- **Page buttons on phones**: In the Mornye style, the back button and the buttons at the top of an opened page now sit on round glass with white symbols, as on albums and playlists, instead of bare blue symbols.
- **Empty pages on phones**: In the Mornye style, an empty page has a larger title and offers its next step as a blue text button instead of a filled one.
- **Now Playing on phones**: In the Mornye style, the song's title, the timeline and play and pause sit lower, closer to the thumb, and the paused cover is a little larger.
- **Page edges on phones**: In the Mornye style, Home, Library, artists and other pages leave a little less space at their sides, and titles, lists and cards line up on one edge.
- **Opening Now Playing on phones**: In the Mornye style, the player grows out of the mini player with rounded corners, and its cover rises from the mini player's, instead of sliding up from the bottom. Swiping the mini player up grows it the same way under your finger.
- **Animated covers in the mini player**: In the Mornye style, a song's animated cover now also moves in the mini player, so closing the player lands the moving cover there instead of swapping it for a still picture at the last moment. A song with an animated cover opens the player by growing the page, without a still square cover rising out of the mini player.
- **Switching tabs on phones**: In the Mornye style, the page you leave and the page you open fade into each other for a moment instead of swapping at once.
- **Albums on phones**: In the Mornye style, an album from your Library or Downloads shows its cover centered above the title, with round Shuffle and Add to Playlist buttons beside Play. Its songs take one line, leave out the album's own artist, and have a More button whose menu starts with Play. The page ends with the release date and "12 songs, 53 minutes".
- **Opening albums on phones**: In the Mornye style, tapping an album or playlist cover on Home, in the Library, on an artist's page or in search opens its page by growing it out of the cover, and closing it or swiping back shrinks it onto the cover again.
- **Page buttons on phones**: In the Mornye style, the back button and the round buttons at the top of a page stay in place while pages slide. The old page's buttons shrink away and the new page's grow in.
- **Settings on a computer**: In the Mornye style, Settings pages now use the same small text, plain rows and thin dividers as the rest of the window instead of the phone's large grouped cards. Switches, sliders and choices are the compact desktop ones, buttons are small capsules, and the page runs in one column beside the category list. Order lists such as Provider Priority and Lyrics Provider Priority are plain rows as well, and their pages use the window's own back button.
- **Radio on a computer**: In the Mornye style, the Live radio, Podcasts and Audiobooks switch, the search field and the Add and More buttons now share one toolbar at the top of the window, which stays in place as you scroll, instead of the large phone-sized controls under the title.
- **Browse on a computer**: In the Mornye style, each Browse tile on the Search page now shows its cover large at one end, easing into a soft blur of the same cover tinted in its color, instead of a small cover on a flat color.
- **Suggested songs on a computer**: In the Mornye style, the suggested songs under a playlist or album now continue the song list above them: a small heading, the same columns without a second header, and an add button on every row. Under an album, the heading and covers start in line with the disc headings and the date below the songs, and the suggested songs use the album's text size. On a computer in either style, the add button and the menu button of a suggested song no longer run past the end of the row. Under a playlist, the artist and album of a suggested song stay under the playlist's own columns.
- **Playlist pages on a computer match album pages**: In the Mornye style, a playlist, Loved and Wishlist page now set Shuffle, Play and Download All from the title's edge as an album page does, with the small back button and no second title in the toolbar. An online playlist gets the same bright Download capsule as an online album, and the notes under a song list line up with the song titles. The All Playlists page searches from a short field in the toolbar, as Albums does, sets its playlists in the album grid's columns and margin, and creates a playlist from a + button in the toolbar. Loved, Wishlist and Favorite artists now sit there with the playlists instead of as cards above the Songs table.
- **Home on a computer**: In the Mornye style, Continue listening, Finish your collection, the Link line, the download queue and the empty states are plain rows on the page instead of cards, in the same sizes as the song lists. An empty Home says so in the same small gray lines and blue button as every other empty page.
- **Downloads page on a computer**: In the Mornye style, each download is a compact row with a thin progress line, and Retry all, Pause and Clear All sit in the page's toolbar.
- **Extension Repo on a computer**: In the Mornye style, extensions are compact rows in one list, each naming its category in gray, with a small Install or Update button, the search field sits in the toolbar, and an extension's page is laid out like an album page.
- **Listening statistics on a computer**: In the Mornye style, the page shows a compact period switcher, the total as one large figure, recent days as thin bars, and the top artists and songs as ranked rows side by side.
- **Equalizer on a computer**: In the Mornye style, the equalizer is a centered column with thin band faders, one-line sliders for tone and the compressor, and a preset pop-up that also holds Save, Manage, Import and Share. Opened from the playing song's menu, it now shows beside the sidebar instead of covering the whole window.
- **Get Info on a computer**: In the Mornye style, the details of the playing song are a compact panel with gray labels in a column before the values and a Done button, instead of the phone's sheet.
- **Network storage on a computer**: In the Mornye style, connections and folders are a plain file list with the kind, host, format and size in gray columns, small buttons for Add connection and Add folder to Library, and the server search in the toolbar. File sizes are shown where the server reports them.
- **Link devices on a computer**: In the Mornye style, the Devices and File changes sheets list devices and changes as plain rows with a checkmark on the playing device, instead of cards inside the sheet.
- **Song information on a computer**: In the Mornye style, a song's page reads like an info window: a small cover and title, then Metadata, Release, Audio and File as labeled rows without cards, with lyrics and the quality checks beside them. Right-click a value to copy it; clicking the file's location copies its path.
- **Metadata editor on a computer**: In the Mornye style, the editor is a form of thin-bordered fields beside their labels, with a checkbox for Explicit, pop-up buttons for choices and Save as the one colored button.
- **Concerts on a computer**: In the Mornye style, an artist's concerts are dated rows under the artist's name, and a concert's page uses the album page's header with Get Tickets as its main button and follows the app's theme instead of a dark gradient.
- **Identify Song on a computer**: In the Mornye style, listening, the result and "no match" are centered in a narrow column on the window's own background, with the result's details and the history as plain rows.
- **Favorite Artists on a computer**: In the Mornye style, favorite artists are a grid of round photos in the Library's columns. Point at a photo for the star that removes the artist, or right-click it.
- **Folders on a computer**: In the Mornye style, the Library's folder view is a file list: subfolders as compact rows above the folder's songs, the folder's path under its name (click it to show the folder in the file manager), and the album page's Shuffle and Play buttons.
- **Editing a playlist's order on a computer**: In the Mornye style, the rows follow the song list's columns with a small drag handle, and the row being dragged no longer shows the rows under it through itself.
- **First-run setup on a computer**: In the Mornye style, setup is one small centered panel per step, with a pop-up button for the language, a path field for the download folder, and Back and Next at the bottom right.
- **Update and notice prompts on a computer**: In the Mornye style, the update prompt and app notices are small alert panels with the notes in a bordered box and the buttons at the bottom right.
- **Search on a computer**: In the Mornye style, results use Home's shelves and the song list: artists, albums and playlists as compact rows or cover shelves under small headings, songs in the song table. Recent searches are plain rows with a Clear All link, Sort opens a menu, and "no results" and errors are a short gray line.
- **Podcasts on a computer**: In the Mornye style, episodes are compact rows like the song list, with a dot for a new episode, a thin line for one you started, and a download button that shows as you point at a row. The chart is a numbered list, and a downloaded episode's row has a menu.
- **Audiobooks on a computer**: In the Mornye style, a book's chapters and bookmarks are numbered rows like an album's songs, with a speaker on the chapter that is playing and the time left on a started one. A book with missing files shows one quiet line with Rescan.
- **New releases on a computer**: In the Mornye style, releases from your favorite artists are the Library's album tiles, grouped by week under a date heading.
- **Home's "see all" pages on a computer**: In the Mornye style, a shelf's full page lays its covers out in rows instead of one sideways shelf.
- **A page that fails to load on a computer**: In the Mornye style, an album, playlist or artist page from a source that fails keeps the window's toolbar and says so in one gray line with Retry, instead of a red card.
- **Incomplete albums on a computer**: In the Mornye style, the page is the Library's album grid with "3 of 12 songs" under each cover.
- **Confirmations and alerts on a computer**: In the Mornye style, every confirmation, error and small prompt is the same compact alert panel as the update prompt: a bold title, a short gray message and push buttons at the bottom right, with the destructive choice in red.
- **Download choices on a computer**: In the Mornye style, the "download from" and quality panel and the missing album songs panel are plain rows under small bold headings, with a check on the chosen source and a Cancel button.
- **Add to Playlist and New Playlist on a computer**: In the Mornye style, the playlist list is compact rows with a small cover and a checkbox, and the new playlist panel is plain rows with Cancel.
- **Speed and pitch on a computer**: In the Mornye style, the panel has thin sliders, the quick speeds as one segmented control, Keep pitch as a checkbox and Reset as a button.
- **Audio info on a computer**: In the Mornye style, the panel lists its facts as plain rows with gray values and thin lines instead of filled groups.
- **Share and Open on on a computer**: In the Mornye style, both panels are plain rows with a Done button, and a link lookup that fails shows a gray note with Retry.
- **Tutorial on a computer**: In the Mornye style, the tutorial after setup continues setup's small panel, with the same step dots and Back and Next buttons, instead of the phone walkthrough in a large window.
- **Listening Rewind on a computer**: In the Mornye style, the story's progress bars no longer sit under the window buttons, the top row drags the window, small arrows at the window's edges go to the previous and next slide, and Share is a push button.
- **Audio analysis on a computer**: In the Mornye style, the Audio Quality Analysis and Hi-Res Authenticity results on a song's info page are labeled rows like the rest of the page, with the charts on the window background and each verdict as one short line.
- **Auto-fill and covers in the metadata editor on a computer**: In the Mornye style, the fields to fill are checkboxes in the form's own column, the found values line up beside the form's labels, and cover choices are small tiles with a thin rim.
- **Hi-res check of several songs on a computer**: In the Mornye style, each song is a plain list row with its result in a small line under the title, red when it is flagged or fails.
- **Convert on a computer**: In the Mornye style, the conversion options are pop-ups beside their labels, with Keep original file as a checkbox and Convert as the panel's one accent button.
- **Adding a network connection on a computer**: In the Mornye style, the add and edit connection page is a labeled form with small rimmed fields, the protocol as a pop-up, Remove at the bottom left and Cancel and Connect and save at the bottom right.
- **Link transfers on a computer**: In the Mornye style, a transfer is a row like a download, with a thin progress bar and a small stop button, and its songs open as compact rows under it.
- **Audiobook folders on a computer**: In the Mornye style, the folders are a plain list with the place and book count under each name, instead of settings cards.
- **Identified song actions on a computer**: In the Mornye style, Play, Open in Shazam and Listen Again stay on one line under the found song.
- **Fetching an artist's discography on a computer**: In the Mornye style, the progress prompt is the same small panel as other progress prompts, with a thin bar and the count in gray.
- **Reviewing metadata changes on a computer**: In the Mornye style, each song lists its changes as rows with the old value in gray beside the new one, a checkbox per field, and Cancel and Apply changes at the bottom right.
- **Choosing a metadata result on a computer**: In the Mornye style, the results are plain rows with a small cover and two gray lines under small headings, with Cancel as a push button.
- **Re-enrich options on a computer**: In the Mornye style, the four ways to update are plain rows with a check on the chosen one, the tags are checkboxes, and Cancel and Review changes sit at the bottom right.
- **Duplicates on a computer**: In the Mornye style, each song lists its copies as plain rows with the quality, the path in gray and a small red delete button, with Keep best for all and Done at the bottom right.
- **Choice panels on a computer**: In the Mornye style, the rows of a choice panel (audio output, transitions, upload folder and others) are short, with a small gray glyph, smaller text and a thin line between them.
- **Sharing lyrics on a computer**: In the Mornye style, the card sits on the left and the lines and the style choices share one column on the right, so both show at once, with small checkboxes and Save and Share at the bottom right. The playing song's More menu now has *Share lyrics* to open it, which a computer had no way to reach before.
- **Empty and failed pages on a computer**: In the Mornye style, a page with nothing to show or one that failed to load says so in a short gray line with a small button, in place of a large picture or a red card.
- **Choosing a network folder for audiobooks on a computer**: In the Mornye style, servers and folders are plain rows on the window, with the current place in gray beside a small Use this folder button.
- **Chapters and the Rewind period on a computer**: In the Mornye style, the chapter list and the Rewind period choice are small rows with a thin line between them; the playing chapter carries a check and each chapter shows its start time in gray.
- **Choosing lyrics on a computer**: In the Mornye style, the lyrics sources are plain rows with their status and a short preview in gray, and the panel ends in Cancel.
- **Lyrics timing on a computer**: In the Mornye style, the panel has no card: this song and all songs each have a thin slider with the value in gray and a small reset button, and the panel ends in Done.
- **Casting on a computer**: In the Mornye style, searching, nothing found and a failed connection are small lines of text in the device panel, which ends in Done.
- **Extension repositories on a computer**: In the Mornye style, the repositories are plain rows with the link and the extension count in gray and a small red remove button, and Add Repository sits in the toolbar.
- **Adding a radio station on a computer**: In the Mornye style, the link and the name are a small labeled form, the result of the check is one line under it, and the panel ends in Cancel and one button that checks the link and then adds the station.
- **Extension forms on a computer**: In the Mornye style, a form an extension asks you to fill in uses small rimmed fields with the label on the rim, and a field with choices shows a pop-up mark.
- **Sharing a link from another service on a computer**: In the Mornye style, the services are small ruled rows with the extension's icon, its name, the link in gray and a copy button.
- **A song without lyrics on a computer**: In the Mornye style, the lyrics panel says so in one small gray line, with Search online and Write lyrics as small buttons under it.
- **Library filters on a computer**: In the Mornye style, source, quality, format, metadata and sort are pop-up menus beside their labels, with Reset at the left and Cancel and Apply at the right.
- **Splitting a CUE sheet on a computer**: In the Mornye style, the tracks are plain numbered rows with their time at the end, under the album and artist in gray, and the panel ends in Cancel and Split into Tracks.
- **Album and show notes on a computer**: In the Mornye style, the notes on a page are small gray text with a More link, and the full notes open in a panel with a Close button.
- **Editing an equalizer filter on a computer**: In the Mornye style, frequency, gain and Q are labeled thin sliders with the value in gray, and the panel ends in Remove filter and Done.
- **Downloading a discography on a computer**: In the Mornye style, the choices are small ruled rows in a panel that follows the window's light or dark look.
- **Custom song order on a computer**: In the Mornye style, the songs of an album's Custom Order are small ruled rows with a gray grip to drag. A playlist's *Edit order* saves from a small blue Save button, and its hint no longer speaks of touching and holding.
- **Editing lyrics on a computer**: In the Mornye style, the lines are small ruled rows with the time in gray, and the timing tools, Cancel and Save are small buttons along the bottom.
- **Comparing two files on a computer**: In the Mornye style, the comparison is a plain panel: the verdict and the summary as small text with thin rules, a thin progress bar, a small channel switch, and a failure as one red line with Retry.
- **Writing a lyrics translation on a computer**: In the Mornye style, each line is a plain ruled row with the original in gray above its field, and the panel ends in Cancel and Save.
- **Sharing your Rewind on a computer**: In the Mornye style, the share panel ends in two small buttons at the right, Share this slide and Share summary card.
- **Selecting songs on a computer**: In the Mornye style, the bar that appears while songs are selected is compact: a small close mark, the count, Select All as a link and the actions as small buttons in a row, with Delete in red text.
- **Filter chips on a computer**: In the Mornye style, the filters above search results, extension categories, radio and equalizer presets are small gray capsules, with the chosen one darker.
- **Importing a playlist file on a computer**: In the Mornye style, the import prompt asks whether to skip downloaded songs with a small check box instead of a phone switch.
- **Library search results on a computer**: In the Mornye style, results are compact rows with a small cover, a 13 pt title and a gray line under small headings, instead of the phone's tall rows. An album without an artist no longer starts its line with a stray dot.
- **Radio genres and countries on a computer**: In the Mornye style, both lists are plain rows with a small gray mark, the station count in gray and a short filter field, instead of the phone's tall rows. The search on the Radio page itself and on its Podcasts tab is the same short field, and the page's genre and country pickers are small gray buttons.
- **Radio station lists on a computer**: In the Mornye style, a list of stations uses compact rows with a small station icon, the details in a gray line, a small heart and the More dots, and the rows shown while stations load have the same size, so the list no longer jumps. The Genres and Countries pages load the same way.
- **Audiobook and server search fields on a computer**: In the Mornye style, the audiobook filter and the music server search are short fields at the start of the page instead of a bar across the window.
- **Library search covers on a computer**: In the Mornye style, the cover layout of Library search uses the same small headings as the rows and sets the album grid's two 13 pt lines under each cover, its shelves use the same cover sizes as the online search, and one kind shown as covers uses the Library album grid's columns. Retry after a failed search is a small push button.
- **Settings on a computer is a list again**: In the Mornye style, Settings shows its categories in a list beside the page, as before 5.5.0, instead of a row of tabs above a centered form.
- **Faster SMB libraries**: Mornye now reads two files from an SMB share at the same time and keeps folders on a connection of their own. Scanning a NAS library is quicker, and folders open without waiting behind the song that is playing.
- **Pages scroll under the status bar**: In the Mornye style on a phone, Home, Library, Radio and the other tabs now show their content passing behind the status bar under a soft fade, instead of cutting it off at a solid band.
- **One button shape on a computer**: In the Mornye style, the buttons on a song's details page and in the tag editor (Save, Pick Cover, Fetch from Online, Check and the rest) are the same small capsules as in every other panel, instead of smaller squared ones.
- **Indonesian is complete**: The 314 texts that still showed in English in Indonesian are translated, among them lyrics translation, song identification, Home's mixes, the lyrics share card, missing covers and reorganizing files.
- **Windows title bar matches the app**: On Windows 11 the title bar and the window's border take the color of Mornye's sidebar, and of the Now Playing page while it is open, instead of the system's gray or accent color. On Windows 10 the bar turns dark or light with the app.
- **Search results as tiles on a computer**: In the Mornye style, the top results of a search and Recently Searched are rounded tiles instead of plain rows. Recently Searched is one row that scrolls sideways, songs end in a More button, and albums, playlists and artists in an arrow.

### Fixed

- **Old results under an empty search field**: Search no longer shows the results of an earlier search below Browse and Recently Searched once the field is empty.
- **Straight columns under an album on a computer**: Suggested songs under an album now keep their preview buttons in one column and line their times up with the album's songs.
- **Headset button with the screen off**: On Android, Mornye now keeps the phone awake for a moment after each press of a wired headset's button, so a press while the screen is off and nothing is playing is not handled late.
- **Bitrate counts only the audio**: The kbps of a song no longer includes its cover, lyrics, tags or padding, which made FLAC and Apple Lossless songs with large covers look higher than they are. This holds for FLAC, M4A, Opus, Ogg and MP3. The song info page shows the new value right away; for songs already in your Library, run *Force Full Scan* in the Library settings.
- **Volume level in percent**: In the Material style, dragging a volume slider now shows the level as 42% instead of 0.42. In Now Playing on a computer the level opens under the slider, where before the top of the window cut it off.
- **Mornye Link on Android** could close the app when a nearby device disappeared while its connection details were being monitored.
- **Moving playback over Link from a phone**: After you moved the music from your phone, the other device could still show it as stopped. It now shows the phone playing, and short seeks are confirmed. Thanks @BartolomeoRusso9.
- **Lyrics with blank braille spaces**: Some lyrics separate words with an invisible braille character. Those words now show with a space between them and light up one by one. Thanks @BartolomeoRusso9.
- **NAS downloads in two formats**: When a NAS folder held the same song as two files in different formats, a scan counted them as one song. Both now show in the Library.
- **Select All in the Library** now selects every song that matches your filters, even when you have only scrolled through the first 300.
- **Saving playlists and backups on Linux** now opens a Save dialog. You can choose the file name and folder, or cancel the export.
- **Linux windows on Wayland** now open without waiting for a hidden window to draw. Moving the window between monitors with different scales keeps the interface at the correct size.
- **Empty folders after moving downloads**: When you moved or renamed a downloaded album's folder, Mornye created the old folder again, empty, each time it started. It now leaves the old place alone.
- **Songs without a track number** no longer come first when a list keeps albums together, such as sorting by Album or Artist. They now follow the album's numbered songs. Thanks @ShormTy.
- **Go to Artist from the player**: For some downloaded songs, Go to Artist opened the artist in a service other than the one at the top of your Metadata Priority. It now looks the artist up in your Metadata Priority order, and when two artists share the name it picks the one the song belongs to.
- **Panels on a computer**: In the Mornye style, a panel such as Details or Speed and pitch let the page behind it show through, so its text was hard to read over colorful covers, most of all in the light theme. Panels are now nearly solid.
- **Editing lyrics in the light theme**: In the Mornye style, the bar that shows where the song is was white on the light sheet and could not be seen. It is now dark there.
- **Lyrics beside the page in the light theme**: In the Mornye style on a computer, the lines that are not being sung were white on the light side panel and could not be read. They are now dark, like the line being sung.
- **Moving playback to your computer with network music**: Songs from a network source such as WebDAV now play on the computer when you move your phone's queue there. Before, the computer answered that it had none of the tracks.
- **Windows app closing by itself**: Mornye on Windows could close at random when another program, such as an overlay or a remote tool, asked the window about its contents. It now answers such requests only when a screen reader (Narrator, NVDA, JAWS or Voice Access) is running. Set the environment variable `MORNYE_ACCESSIBILITY=1` to answer them always.
- **Windows crashes on AMD graphics cards**: Mornye now draws with the older renderer on AMD graphics, to avoid the freezes and crashes that some Radeon users saw since 5.4.0. Set the environment variable `MORNYE_IMPELLER=1` to use the new renderer again.
- **Exclusive output on Windows**: Exclusive playback now moves to the new device when Windows switches its output, for example to headphones, and keeps the volume and mute you set. A device that refuses exclusive access plays through the Windows mixer, and Mornye tries again when another device takes over. Thanks @xCrypti.
- **Sharper full-screen covers in the player**: A cover that fills the top of the player was drawn from a picture only as wide as the screen and then enlarged, so thin lines looked jagged. It now uses a picture as tall as the cover is drawn.

## [5.5.0] - 2026-12-01

### Added

- **Live Radio, Podcasts and Audiobooks**: A new *Radio* tab plays live stations, follows podcasts with new episodes on Home, and plays audiobooks from your folders with chapters and bookmarks. Turn it on in *Settings > Podcasts and audiobooks*.
- **Flatpak for Linux**: Install Mornye from the release bundle and open it from the application menu.
- **Dolby Atmos on Windows**: Dolby Digital Plus and AC-4 songs play through Windows' own Dolby decoders. Thanks @xCrypti.
- **CUE Sheets Play Directly**: An album kept as one file with a `.cue` sheet plays track by track from your Library, without gaps.
- **Download Missing Songs of Every Album**: The *Incomplete albums* page on Home finds the songs your albums are missing and queues them.
- **Artist Radio Stations**: Home offers stations built around the artists you play most.
- **More Under an Album**: *More by* the artist, *Featured on* your playlists and *You might also like*.
- **Share and More on Albums and Playlists**: A Share button and a More menu with the page's other actions.
- **Mornye Link Syncs Your Profile and Settings**: Two new switches on the Link page, off until you turn them on.
- **Lyrics in the Widget and the Notification**: The line being sung can show in the home screen widget and, on Android, in the notification.
- **The Player Names Your Speaker**: "Playing on" with the name of your Bluetooth headphones, speaker, AirPlay device or TV. Thanks @pedroandresecheverria.
- **Moving Background**: The cover's colours can drift slowly behind the player. Off by default. Thanks @pedroandresecheverria.
- **Animated Covers Fill the Screen in Mornye**, with an option to hide the status bar too. Thanks @PrathxmOp.
- **Edit Your Library in Mornye**: Hide Library sections and drag the rest into your own order.
- **Skip Songs With the Headset Button**: On Android, press twice for the next song and three times for the previous one. Thanks @Mohitkadu16.
- **Release Date Sort Keeps Albums Together**, each album whole and in track order. Thanks @re-code-sh.
- **Show in Finder or File Explorer**: On a computer, a right click on a song or a folder shows where its file is.
- **Settings as a Sheet in Mornye** on phones and tablets.

### Improved

- **Mornye on a Computer Looks Native**: A graphite window with a slimmer sidebar, buttons and search in the window's top row, Settings as a settings window, glass menus you can drag through, and a reworked player bar with a lossless mark, a favorite star and a volume bar that grows in place.
- **Library on a Computer in Mornye**: Album pages set a large cover beside the songs, *Songs* is a sortable table where you pick the columns, artist pages list every album with its songs, and *Recently Added* groups your albums by month.
- **Lyrics and Up Next Beside the Page in Mornye** on a computer, with Clear, drag to reorder and a menu on every song.
- **Now Playing on a Computer in Mornye** slides up from the bottom, and the cover steps back while music is paused.
- **Radio on a Computer in Mornye** lines up with Home, with stations and episodes in rows you page through sideways.
- **Tablets and Foldables**: Pages use the whole tablet screen, and flip and fold phones get a player that fits their cover screen.
- **Mornye on Phones**: The tab selection moves as glass, menus are smaller, holding a song or the mini player lifts it over its menu, and the big page title starts right under the status bar and scrolls away with the page.
- **Clear Glass**: The *Clear* end of *Glass clarity* now drops the frost entirely.
- **Lossless Label in the Mornye Player**: A small *Lossless* or *Hi-Res Lossless* plate under the timeline. Tap it for the details.
- **Player Cover Has Its Own Size**: A new *Cover size* slider, and the next song's animated cover is ready before it starts.
- **Artist and Album Sorts Follow the Album**. Thanks @ShormTy.
- **Artist Pages Offline**: An artist opens from your Library when there is no connection.
- **Preview Songs You Have Not Downloaded** in your own playlists and the Wishlist.
- **Suggestions Follow Your Metadata Priority**.
- **Empty and Greyed Out Pages Say Why**, and progress shows where nothing did before.
- **Questions Before Losing Something**: Leaving unsaved edits, or deleting a server or a preset, now asks first.
- **Smoother Mornye**: Sheets no longer stutter, the player follows your finger, and it lands on the mini player with a small bounce.
- **Top Picks Banners** are soft folds of colour that move slowly.
- **Tidier Settings, Messages and Search**: Rows line up, counts and dates follow the app language, and a failed search offers *Retry*.
- **Faster**: Folder scans, the Hi-Res check, Home and the widget take less work.
- **Clearer Logs**: With *Detailed Logging* on, the log names each automatic pause and play, the media buttons you press and what a DLNA TV did.

### Fixed

- **Crash When Coming Back to the App** on some Android phones.
- **USB DAC Paused and Played by Itself** with the *Direct USB driver* and *Play when headphones or a car connect* on.
- **Casting Stopped at a Song the Receiver Refused**: The next song now plays.
- **DLNA TVs**: Playback no longer gets stuck when a TV never starts a song or pauses itself at its end, a song stopped on the TV shows as paused, a busy or slow TV keeps the session, and stricter TVs accept songs from the phone.
- **Holding Play/Pause** on headphones or a DAC no longer toggles again and again.
- **Direct USB Hung on Stop** when a DAC stopped answering.
- **Bluetooth Play Button Did Not Resume** on some Android phones.
- **Direct USB Paused by Itself** a second after a song started on some phones.
- **Lyrics Behind the Song on the New Playback Engine** on Android.
- **Share Cards With a Broken Corner** on some Android phones.
- **Long Song List Jumped Back Up** in a Library of more than 300 songs.
- **Lyrics Saved Into the Wrong Song** after a swipe in the song details.
- **Tags Lost When Editing Some MP3s** with an ID3v2.4 extended header. Thanks @SelmanBoray.
- **Download Discography Found No Songs** without a chosen download service, and "Not found on any service" now names the one service that was asked.
- **Settings Without a Scrollbar on a Computer**.
- **Linux**: The .deb installs on newer Ubuntu and Debian again, and the AppImage no longer piles up hidden files.
- **Windows**: The player shows the cover saved inside a file.
- **Desktop Playlists**: Songs from the Local Library play on a double click.
- **Logs** stay where you scrolled.
- **Player on Its Side**: Now Playing fits the screen in landscape.
- **Choosing a Folder on iPhone and iPad** opens on your folders, where *Open* works.
- **Find Moved Downloads** relinks downloads from storage that was removed.
- **Mornye Glitches**: No gray flash when an album opens, no shadow left behind when the player closes, switch thumbs stay visible during a tap, and menus open next to their button at every interface size.
- **Smaller Fixes** in setup, downloads, Link, network storage, the equalizer, extensions, cache, statistics, screen readers and four translations.

## [5.4.5] - 2026-11-24

### Added

- **Parametric Equalizer**: Switch between Graphic and Parametric modes with up to 20 custom filters (peak, low shelf, and high shelf; 20 Hz to 20 kHz, +/-24 dB, Q 0.1 to 20), exact numeric entry, and import/export of plain-text AutoEQ-style filter lists (`Preamp` and `Filter` lines). Supported on Desktop, iOS, and Android (via the new playback engine DSP).
- **Personal Home & Dedicated Search Tab**: Home is now always your personal page in both Material and Mornye styles, while Search becomes its own tab/destination opening directly on the extension feed (*Search feed*). On Material Home, the old gray search prompt row was removed so the greeting leads straight into your sections, with a one-time tooltip for existing installs.
- **Recommended for You**: Added a daily cached *"Recommended for you"* shelf on Home suggesting tracks outside your Library based on your most played, recently added, and loved songs.
- **Expanded Home Mixes**: Added **Deep Cuts** and **Year Mix**, daily rotating Artist Mixes and extra genres, balanced variety across mix types, and up to 12 mixes on Home. *On repeat* falls back to Library albums when there is no listening history yet.
- **Home Shows Your Collection & Edit Home**: Home gains a status line under the greeting (songs added since your last visit, downloads in progress), *Finish your collection* (wishlist songs, albums missing songs, recognized songs not in your Library, failed downloads), a Hi-Res shelf while a DAC or exclusive output plays, and a row for a connected Link device. *Edit Home* at the end of the page reorders sections and shows or hides them; *Finish your collection* and *On repeat* start turned off.
- **Pin to Home & Your Own Shortcuts**: Pin albums, playlists, Loved, artists, genres, and folders to Home with a long press in the Library (up to 12), and remove any Home shortcut, the built-in ones included, so the grid can hold only what you picked.
- **Quick Play on Home**: A grid of nine songs from your Library sits under *Shortcuts* (under *Continue listening* in the Mornye style), and one tap plays a song with the other eight queued after it. It leads with the songs you play most and fills up with picks from your Library that change each day, and it can be moved or hidden in *Edit Home*.
- **Recommendations That Learn More**: With *Personalized autoplay* on, *Recommended for you* puts the songs that fit your taste first, Autoplay and mixes place songs you have not played yet through their album, credited artists, and genre, and learning now knows whether you listen on the speaker, wired headphones, Bluetooth, a DAC, a car, or another device. *Settings > Playback* shows how your mixes and recommendations are received once there is enough to measure. Everything stays on your device.
- **Cast to DLNA and FCast Devices**: Besides Google Cast, the app now finds DLNA / UPnP speakers and TVs and FCast receivers on your Wi-Fi network and plays your queue on them with play, pause, seek, and volume. On Android, *Audio Output* gains *Other TVs and speakers* under *Cast to TV*; on iOS and desktop they appear in the same list as Google Cast devices.
- **Update Metadata Over Mornye Link**: Songs you saved from a connected computer or phone can take the tag changes made there since. *Update metadata* on the Link page lists the saved songs that differ, shows each differing tag as the value on this phone and the value on the other device with its own switch, and changes nothing until you confirm.
- **Albums in Mornye Top Picks**: *Top Picks for You* on the Mornye Home now offers albums next to your mixes, each as a tall card whose cover runs on into a soft blur under the title, and the color backgrounds of mix banners now drift gently (they stay still when the system asks for reduced motion and on low-end devices).
- **Recommendations by Genre & Top Picks Page**: The arrow next to *Recommended for you* on Home opens a page with today's suggestions and a shelf for each of your Library's main genres. On the Mornye Home, the arrow next to *Top Picks for You* opens every pick sorted onto its own shelf: *Made for You*, *From your Library*, *New releases*, and the picks of your Home feed extension.
- **Full Profile Page**: Tapping your profile in Settings now opens a complete listener profile with *All time* totals and streaks, *Last 30 days* activity, *Last 12 months*, *Music taste* by genre with a color for each, *Listening habits*, *Time of day*, *Decades*, *Sound quality*, *Top artists/albums/tracks*, and collection counts (profile editing moved to *Edit profile*). *Now playing* shows how far the song has played, and *Listener type* describes you with up to five of 22 traits (such as *Night owl*, *Jazz at heart*, *Throwback lover*, or *Quick skipper*); the two leading ones also show under your name and on the Settings profile row.
- **Share Your Profile**: *Share profile* turns your profile into a story or square image with your photo, your leading listener type in large type, listening time, music taste, top artists and tracks, and sound quality. Choose what shows and the background, then save or share it.
- **Download Focus Mode (External Player)**: Selecting *External player* hides built-in-player-only UI across Home, Library, Profile, and Settings without deleting your queue, listening history, or preferences, focusing the app on downloading and file management.
- **Manual Lyrics Translation Editor & Readable Tags**: Add and edit lyrics translations by hand directly from the player. Saved translations and romanizations now write as readable plain-text tags (`[x-translated:...]`, `[x-romanized:...]`, `[x-translated-words:...]`) in `.mlrc` (`[x-mlrc:2]`) and embedded tags while staying backward-compatible with legacy base64 tags.
- **Customizable Share Lyrics Cards**: Added a *Style* pane with card shapes (**Story** 1080x1920, **Square** 1080x1080, **Wide** 1920x1080), text sizes (**Small / Auto / Large**), alignment options, and a **Save** button to export as PNG without storage permissions.
- **Share a Song's Name or Link**: *Share* on a song now offers **Share name** and **Share link**. Share link looks the song up on your installed extensions and shares its link on the service you pick.
- **Lock Screen Lyrics Title Option**: Added *"Keep the song title"* under *Lyrics on lock screen* so the active lyric line replaces the artist field while keeping the song title visible.
- **Full-Screen Cover Controls**: Added **Whole cover** (keeps full-screen artwork square at full width without side cropping) and **Cover fade** (**Short / Medium / Long**). On Mornye, still full-screen covers now end with a soft blur transitioning into a matching solid edge color.
- **Direct USB DAC Resampling & Rate Cap**: Automatically resamples tracks whose native sample rate a DAC rejects using a Kaiser windowed sinc polyphase filter (130 dB stopband, triangular dither for 16-bit output), reads UAC2 clock ranges, remembers working rates per DAC, and adds a **Highest sample rate** setting in Direct USB. A **Dither type** choice (**TPDF** or **TPDF HP**) picks the dither added to converted songs on a 16-bit output; TPDF HP moves the added noise to high frequencies where it is harder to hear.
- **AutoMix Beat Matching**: Added a *Beat matching* setting (**Standard**, **More often**, **Most often**) controlling how often AutoMix aligns beats between tracks, synced across devices via Link.
- **Simple Audio Quality Label**: Added a **Simple** audio quality badge mode (*Hi-Res*, *Lossless*, *Dolby*, or format name) for the Library and full player.
- **Multi-Track Authenticity Chart**: Batch Hi-Res / authenticity checks now overlay average spectra on one shared chart with color-blind-safe per-track colors.
- **Drag-to-Select Songs**: After a long press selects a song, slide your finger up or down to select or deselect multiple songs with automatic edge scrolling.
- **CSV Import with Track Links**: Supports `URL`, `Link`, `Track URL`, and `Track Link` columns (including album and playlist links) via matching extensions, with ISRC and stricter title/artist fallbacks.
- **Library, Queue & Desktop Actions**: Apply one cover image to all selected songs in *Set common values*; added *Re-download* and *Copy title* on track details; added copy/open-album actions for downloads and desktop library items, delete on the desktop album selection bar, desktop scroll arrows for Home shelves and Equalizer band faders, and extension names on verification prompts. *Up Next* gains a button that saves the whole queue, in its order, to a new or existing playlist.
- **Animation Speed Setting**: Added *Settings > Appearance > Animation speed* (0.5x to 2x) governing page transitions, player motion, sheets, snackbars, banners, and UI animations.
- **Turn Quiet Songs Up**: *Volume normalization* used to only turn loud songs down, so songs mastered quietly stayed quiet and the app sounded softer than other players. The new *Turn quiet songs up* switch under it raises those songs too, by up to 12 dB. On phones and Macs a limiter holds back their loudest moments; on Windows and Linux they may clip.

### Improved

- **Material 3 Motion & Scrolling**: Material pages now push solidly with distance-driven fade, pop as a receding card, follow the Android **predictive back gesture** live, and cache scaled transition frames as pictures to eliminate glyph-atlas jank. The Material full-screen player expands and collapses as one solid expressive spring surface, and Android Material lists use native Android fling physics while keeping bounce at both ends. A song's cover now flies back to its row on a back swipe, just as it does on a back press.
- **Mornye / Apple HIG Liquid Glass Alignment**: Removed Liquid Glass from content surfaces (reserving it for navigation and controls), adopted Cupertino buttons, menus, activity indicators, grouped settings lists, and expanded Cupertino icons, unified Liquid Glass springs, and removed staggered row delays on Mornye lists. Mornye's glass now follows the iOS 27 look on the tab bar, mini player, and controls at the default *Glass clarity*, and switch and slider thumbs turn to glass while you hold them.
- **Material 3 Expressive Consistency**: Connected option rows across song lists, search results, artists, albums, playlists, menus, loading skeletons, track details, and all bottom sheets; solid container colors without extra outlines; auto-widened menus and content-sized sheets; start-aligned plain lyrics and cleaner instant-apply search sorting; the desktop player bar gains shuffle and repeat beside the playback buttons, and its other buttons join one connected group in which Lyrics and Up Next fill while their panel is open.
- **Roomier Page Headers**: On phones, album, playlist, and folder pages show at most two buttons at the top and keep the other actions, such as saving songs to this phone or keeping them offline, in one menu, so the buttons no longer sit against each other.
- **Play From Search**: Tapping a song in Search that you already have now plays it, instead of only saying it is already in your Library.
- **Shorter Settings With an External Player**: With *External player* chosen, Settings leads with what shapes a download, hides the categories that only serve the built-in player, and offers the player choice as one row. Link stays listed once it is set up.
- **Accessibility & RTL**: Enforced an 11 pt minimum text floor, full touch targets, and proper RTL mirroring for navigation, sliders, and Rewind taps. Theme changes switch at once when the system asks for reduced motion. Album and artist headers show the still cover instead of the motion cover when the system asks for reduced motion.
- **Smaller Packages Across Platforms**: Icon tree-shaking, stripped unused font axes, compact binary pinyin data, trimmed concert timezone data, deduplicated LGPL license text, desktop code compiled out of mobile builds, Android resource/asset shrinking, dropped FFmpegKit plugin on macOS/Linux desktop, and size-optimized Rust builds (keeping FLAC decoding and the extension JS engine at full speed, without UniFFI on desktop, and with trimmed SQLite).
- **Faster Start**: The app opens sooner. It reads your settings once, checks storage after the first screen, and on phones starts Mornye Link only once you use it. The home screen widget no longer holds up the app when the launcher refreshes it.
- **Smoother Player**: Opening, closing and changing songs take less work in the full player, the mini player, the lock screen controls and the widget, and a song's colours now change together with its cover. Menus over the player, motion covers, lyrics with word timing and the equalizer curve take less work too.
- **Lighter Home & Pages**: Home no longer reloads after every download or for sections you hid. Album, playlist and folder pages keep their header steady as you scroll, Mornye *Top Picks* banners rest while out of sight, and Library covers fade in at your *Animation speed*.
- **Faster Library & Search**: Scans read most covers together with the tags. In a large Library, searching albums, artists and lyrics, sorting by size and cleaning up History are faster, and History no longer locks up when several things save at once.
- **Smoother Desktop**: Resizing the window, sliding the sidebar or the Lyrics and Up Next panels, and moving the pointer over track lists no longer redraw the whole window, and covers decode once at the size they show. Dropping many files no longer stalls the window, and resizing the borderless Mac window by its edges is smoother.
- **Downloads, NAS & Mornye Link**: Long download queues start without a pause and keep less in memory. NAS folder scans update their counter four times a second, Subsonic servers scan faster, and Mornye Link shares a large Library sooner. Songs that Direct USB resamples start sooner, and extension icons show at once.
- **Dependencies & Toolchains**: Updated Flutter to 3.50.1, FFmpegKit to 3.0.0 (FFmpeg 8.1.3), Android Gradle Plugin to 9.5.2, Gradle to 9.9.2, AndroidX Lifecycle to 2.11.1, and Rust and Dart dependencies.

### Fixed

- **Closing the Material Player**: Closing the full player with the back gesture now flies the cover into the mini player, as the close button and the back button do, instead of sliding it down with the page. The player also closes as quickly as it opens, the cover no longer jumps in size when you let go of a drag, and closing the player again while it is still opening takes the cover straight back.
- **Previous Song When Closing the Player**: After you skip songs in the full player, closing it no longer shows the previous song's cover and title in the mini player for a moment before they fade to the new song.
- **Music After a Call on Android**: Music paused by a call now plays on once the call ends, also after calls in other apps that never hand the sound back, and it waits until the call has fully ended. If the song does not move when it starts again, it reloads at the same spot, so a skip is no longer needed to get it playing.
- **Playback, Previews & Cast**: Re-fetches expired preview URLs and falls back across extensions; respects *Metadata Priority* when opening artists or albums; eliminated cover flicker/blink when opening track details or collections; falls back to embedded artwork when web covers fail; preserves the last session when the system stops playback; fixes continuing through an album or playlist from a local tap; keeps Android awake and advances cleanly to the next track on Cast; fixes black screen from lingering touches after closing the player; keeps Mornye player corners rounded while moving; lines up the song title and buttons with the small cover above the Mornye lyrics and Up Next; shows a single cover while the Mornye player closes onto the mini player, also when the page is scrolled meanwhile; and aligns album descriptions under the sheet's rounded top edge. On iPhone, iPad and Mac, moving an equalizer control no longer lets a moment of sound through without the equalizer, which could be heard as a small tick.
- **Search Opening on Recent Searches**: If you had turned the feed off to see your own Home, Search now opens on the feed again instead of only your recent searches. You can still turn it off under *Search feed*.
- **Home With an External Player**: A tap on a *Recently added* song on Home now opens it in your chosen player instead of the built-in one.
- **Direct USB DAC**: Keeps playing when another app plays a sound, pausing only for a call; releases idle DACs so other apps retain audio, restores initial DAC volume on exit, downloads network tracks fully before USB playback, and handles smaller USB endpoints reliably.
- **Lyrics & Translations**: Lyric lines follow the sung language direction while translations follow their own setting; aligned translation editor rows and icon; fixed Android pinyin data loading.
- **Network & Link**: Automatically rebinds the local playback proxy after iOS closes its listener, and keeps manually typed computer addresses in Link instead of overwriting them with discovery results.
- **Downloads & Platforms**: Keeps failed downloads in the queue across restarts; keeps download and Library scan progress updating on Android after the system closes the app's window while music keeps playing; allows absolute Windows download directories in the extension sandbox; fixes the Android player widget prior to Android 12; fixes dragged row offset under UI scaling; releases desktop audio devices cleanly on exit and keeps outputs open across gapless track changes; fixes desktop crashes when moving windows across displays; disables Impeller automatically on Linux with NVIDIA drivers and aligns the Linux system unwinder; the Play button on desktop album and playlist pages is as tall as the buttons beside it again. In the Material style on iPhone and iPad, pulling a list down to refresh no longer opens a gap under its pinned title.

---

## [4.9.6] - 2026-09-07

### Added

- **Batch Metadata Editing**: Set shared metadata values for multiple tracks and review changes before writing. Empty inputs retain existing values; track titles, numbers, and ISRCs remain unchanged in this mode.
- **Bulk Duplicate Cleanup**: Keep the best copy across all duplicate groups, with confirmation before lower-quality files are deleted.
- **Build Identification**: Show the compiled short Git commit on the About page to distinguish test builds with the same version number.

### Fixed

- **Verification Notifications**: Open the pending verification challenge when its notification is tapped, including when the app is resumed or launched from the notification.
- **Verification During Fallback**: Prepare each provider's session before checking availability, retain the identity of the provider requesting verification, and pause fallback for its challenge instead of treating verification errors as an unavailable track.
- **Verification Callbacks**: Preserve shared challenge identity and callback retries so concurrent requests do not lose the active verification flow.
- **Download Timeouts**: Bound stalled stream resolution without applying that timeout to established transfers that are still downloading data.
- **Fallback Quality**: Translate provider-specific quality options by audio type, avoiding accidental selection of spatial audio for ordinary lossless downloads.
- **Track Matching**: Handle differences in artist-credit order, capitalization, punctuation, and title annotations while retaining checks for different recording versions. Matching recording IDs and names can also resolve inconsistent catalog durations without accepting short previews.
- **Collection Metadata**: Preserve genre, label, copyright, comments, and UPC when loading album and artist tracks or opening extension albums, playlists, and artists. Also retain album credits and audio-quality fields previously lost when rebuilding track objects. This fixes missing tags when optional metadata enrichment is disabled.
- **Metadata Enrichment**: Retain existing track fields during enrichment and preserve Opus tags during batch metadata updates.
- **Native Download Formats**: Remove the legacy rule that automatically converted `HIGH` quality downloads to MP3. Preserve native M4A/MP4 containers unless the user enables automatic conversion.
- **SAF Output Files**: Publish converted audio with the final format's extension, preventing MP3 data from being saved with an M4A filename and subsequently failing metadata or lyrics reads. Preserve Unicode document names and avoid overwriting existing FLAC conversion outputs.
- **Album Folders**: Resolve missing album names from finalized metadata before publishing downloads, including spatial-audio downloads resumed after verification, instead of retaining an early `Unknown` folder choice.
- **SAF Metadata Reads**: Restore temporary-file fallback when a file descriptor cannot be read, while allowing valid audio files with no embedded tags.
- **Opus Quality Labels**: Recognize Opus inside M4A/MP4 containers, read its bitrate and sample rate, and avoid displaying container sample depth as lossless bit depth. Keep the Opus badge when bitrate is unavailable.
- **ReplayGain**: Write and verify native Opus R128 gain tags while preserving audio and artwork, retain playback normalization for SAF descriptor leases, and refresh normalization after saving. Reject incomplete loudness scans and report unsupported decoders clearly.
- **Download Quality Picker**: Restore downward drag dismissal and size the sheet to its content rather than leaving excessive empty space.
- **Search and Library**: Let newer live searches supersede cancelled requests, keep large playlist-picker queries within SQLite parameter limits, and make missing-file cleanup safer around temporary SAF access failures.
- **Artwork and Layout**: Preserve provider-supplied high-resolution artwork, fix collapsed-header title overlap, and improve adaptive phone and tablet layouts.
- **iOS and AltStore**: Isolate download-progress subscriptions, restore local iOS builds, and match the AltStore source bundle identifier to the released IPA.

### Improved

- **Memory Use**: Release discarded extension runtimes and reclaim idle native download memory after the queue finishes. Bound cover-cache usage and decode artwork at sizes appropriate to its layout.
- **Large Libraries and Queues**: Reduce progress-update allocations, stream scan snapshots, page cleanup work, and reuse history and collection lookups across rebuilds.
- **Metadata and Search Performance**: Share bounded MP3 tag/cover reads, read SAF metadata through descriptors when possible, decode large extension search responses outside the UI isolate, and copy only requested extension storage values.
- **UI and Maintenance**: Batch cached-artwork validation, retain platform-link lookups across rebuilds, share batch-action settings, and resolve analyzer diagnostics.

### Compatibility

- **iOS Requirement**: The minimum supported iOS version is now 16.0.
- **AC-4 ReplayGain**: AC-4 loudness analysis still requires decoder support unavailable in the current bundled FFmpeg build. This release improves the failure message; it does not add an AC-4 decoder.

---

## [4.9.5] - 2026-08-31

### Added

- **Direct Lyrics Sources**: KuGou, QQ Music, and Genius now fetch lyrics directly from their source services instead of relying on the Paxsenix proxy. Direct QQ Music results provide line-synced LRC, while Genius pages preserve every verse and chorus container.
- **Sleep Timer**: Stop playback after a selected duration or when the current track ends.
- **Resilient Backup Format**: Backups now use the compact `.sflb` extension and a versioned, streaming ZIP format that avoids loading the complete library and cover archive into memory.
- **Resolver Fallbacks**: Expanded cross-platform link resolution with additional fallback services while retiring endpoints that are no longer available.
- **Library Metadata Tools**: Filter tracks by lyrics availability and perform additional metadata maintenance directly from the Library.

### Fixed

- **Download Reliability**: Restored reliable provider fallback retries, prevented stale cancellation state from aborting new attempts, preserved finalized metadata and Library quality labels, and reduced duplicate transfer work.
- **Library Availability**: Recover from transient file-availability races without showing misleading missing-file indicators; stabilize completed-download artwork, labels, and playback actions.
- **Library Scrolling**: Prevent multi-touch and pinch recognition from unexpectedly interrupting vertical grid scrolling.
- **Playback Controls**: Keep Library play/pause actions synchronized with the internal player and handle headset media controls correctly.
- **Download Notifications**: Hide meaningless `0.0 / 0.0 MB` totals when a provider cannot report the transfer size.
- **Search Compatibility**: Cache unavailable SQLite FTS5 capability and continue with the LIKE fallback without repeatedly attempting unsupported virtual tables.
- **Android Build Compatibility**: Keep internal lyrics search result types out of the gomobile API so Android ARM bindings generate successfully.

### Improved

- **Download Pipeline**: Stream concurrent native queue work, reduce progress wakeups and log churn, reuse prepared extension context, and harden resumable transfer handling.
- **Extension Runtime**: Coalesce signed-session lifecycle work, refresh provider health outside the download path, reduce JavaScript bridge overhead, quarantine stalled runtimes, and bound native queue state.
- **Network Performance**: Improve IPv4/IPv6 connection fallback, DNS validation, HTTP connection reuse, retry draining, and rate-limit coordination.
- **Library & Metadata Performance**: Use staged database updates, incremental scan reconciliation, coalesced MusicBrainz/Deezer lookups, and fewer redundant metadata probes and rebuilds.
- **Playback Performance**: Stream SAF tracks through descriptor leases instead of retaining many complete temporary song copies.
- **Lyrics Performance**: Coalesce identical provider requests, cancel losing lookups, and persist positive and negative results.
- **Playlist Import**: Batch metadata enrichment with bounded concurrency instead of resolving every imported track sequentially.
- **Extension Store**: Coalesce registry requests, use conditional responses, and avoid holding cache locks during network activity.
- **App Updater**: Resume interrupted APK downloads, publish completed files atomically, and verify SHA-256 checksums when a release provides one.
- **Codebase & APK Size**: Removed generated and duplicated code, tightened Android R8 keep rules, and standardized supported ARM release outputs.
- **Diagnostics**: Removed noisy navigation and high-frequency progress logs while retaining actionable failures and performance data.
- **Dependencies & Localization**: Updated Flutter, Go, Android, and native dependencies and merged the latest Crowdin translations.

### Security

- **Extension Sandbox**: Prevent raw FFmpeg argument/path escapes, restrict extension file and network access, and harden DNS resolution against private-network bypasses.
- **Credential Protection**: Encrypt extension storage with a platform-provided master key and strengthen OAuth callback state with short-lived, single-use nonces.
- **Network & Memory Safety**: Bound cover and response downloads, redact JSON credentials, cookies, and signed URLs from exported logs, and update Go to 1.26.6 security fixes.
- **Release Workflow**: Validate manually supplied versions and pin sensitive GitHub Actions dependencies.

---

## [4.9.0] - 2026-08-25

### Added

- **Metadata Editing & Identity**: Edit release tags, write release identity fields, render UPC barcodes, preserve provider metadata, and add provider traceability and download-attribution comments.
- **Cover and Quality Details**: Inspect embedded-cover dimensions and resolution, retain the best available artwork, and choose combined or bit-depth/sample-rate quality labels.
- **Automatic Conversion**: Optionally convert downloaded lossy sources automatically while preserving the selected SAF destination.
- **Explicit Track Badges**: Show explicit-content badges in track titles without duplicating the indicator across metadata sources or conversions.
- **Library Storage Folders**: Scan and manage multiple storage folders, with live scan progress and readable SAF locations.
- **Playlist Actions**: Play tracks from playlist results and keep the source provider ID available for recent playlists.
- **Log Export Tools**: Copy selected diagnostic log entries directly from the log viewer.

### Fixed

- **Download Queue Recovery**: Restore user-paused items, recover batches after worker timeouts, resume short clean EOFs, and unblock the queue after verification cancellation.
- **Download Storage & File Naming**: Preserve the selected SAF destination, defer unsafe background starts, normalize MP4 audio extensions according to the actual codec, preserve retained files during duplicate cleanup, and keep iOS security-scoped download-folder bookmarks.
- **Provider Matching**: Accept matching tracks across releases, match by primary artist, preserve collaboration albums, and retain source release fields during enrichment and conversion.
- **Metadata and Lyrics**: Honor provider priority and the selected lyrics extension during autofill, normalize Genius responses, and support batch metadata review with verification prompts.
- **Library Stability**: Keep folder actions discoverable, restore live scan counts, clear recent activity permanently, and batch SAF orphan inspection without losing retained records.
- **Audio Analysis**: Bound spectrogram memory, reject false low spectral cutoffs, and avoid unsupported analysis results.
- **Playback and UI**: Improve timed-lyrics highlighting, align track badges and metadata layouts, and update tutorial and Library play-button copy.
- **iOS Scanning**: Correctly handle library scan-count output on iOS.
- **Startup Compatibility**: Prevent concurrent database startup locks.
- **Accessibility**: Add semantic labels to interactive controls.

### Improved

- **Library Performance**: Stream library scans and optimize queue/history queries to reduce memory use and refresh work on large libraries.
- **Metadata Pipeline**: Move cover-resolution selection into extensions and prioritize configurable extension settings during enrichment.
- **Download Metadata**: Preserve final provider metadata through verification and conversion so Library records remain grouped and complete.
- **Dependencies**: Update the Flutter and Go dependency sets used by the release.

---

## [4.8.5] - 2026-08-01

### Added

- **Searchable Settings**: Search both top-level pages and controls inside them. Opening a nested result now scrolls to the matching control and briefly highlights it.
- **Album Multi-Select Download**: Select several tracks in an album and choose the provider and quality once for the whole selection.
- **Player & Queue Controls**: Repeat Off/All/One modes, swipe up from Now Playing to open the queue, move queued tracks up or down, `Download next`, and one-tap retry when connectivity returns.
- **Playback Session Restore**: Restore the previous queue, track, technical quality, and playback position after the app process is restarted.
- **Track Navigation**: `Go to Album` is available from track actions, including sparse search results, and `Open on...` exposes supported platform links.
- **Library Views**: Playlist filtering, a configurable default Library view, a missing-ISRC filter, and clearer horizontally scrollable filter chips.
- **Quality Labels**: Choose between measured bitrate labels and classic bit-depth/sample-rate labels. High-bitrate tracks receive a distinct badge color, and lossless average bitrate is shown in Track Metadata.
- **Duplicate Review**: Detect ISRC duplicates beyond FLAC, review matching files, and keep the preferred copy.
- **M3U Playlists**: Import M3U/M3U8 playlists and export Library collections as M3U8.
- **Metadata Sources**: Choose a specific extension for online auto-fill, use extension-defined custom search, or manually fetch metadata from MusicBrainz.
- **Cover Tools**: View the current embedded-cover dimensions, preview the dimensions of a fetched cover, resize embedded artwork, and select the best available online cover candidate.
- **Android Download Widget**: Monitor the active download queue from the Android home screen.
- **Appearance Controls**: Adaptive detail-page colors derived from cover art and an optional force-backdrop-blur setting for lower device tiers.
- **Audio Processing**: Very-high-quality SoXR resampling settings for supported lossless conversions.

### Fixed

- **Provider Matching**: Honor the explicitly selected provider and reject mismatched provider results that could download a cover or unrelated song with the original album metadata.
- **Verification & Sessions**: Coordinate one verification flow across sequential and parallel album downloads, follow canonical gateway/provider error contracts, block challenged session generations, and prevent stale requests from invalidating a newer session.
- **Verification Alerts**: Notify the user when downloads pause for verification and recover signed-session bootstrap failures more reliably.
- **Download Storage**: Recover from an unwritable selected folder, retain published files when bookkeeping fails, and keep cancelled items retryable after app restarts.
- **Quality Variants**: Complete alternate-quality downloads reliably and append technical quality to filenames only when a real filename collision exists.
- **Library Stability**: Keep rows and cached history visible during active downloads and refreshes, retain records when deletion fails, and backfill/persist local bitrate metadata without opening every track.
- **Playback & Lyrics**: Refresh lyrics after automatic track changes and cold starts, reject empty embedded lyric payloads, preserve technical quality between tracks, and restore playback position reliably.
- **WAV & AIFF Metadata**: Preserve supported tags and artwork through conversion and metadata editing.
- **Audio Analysis**: Wait for complete FFmpeg metrics, isolate analysis from active downloads, detect effective/full-band spectral cutoff more accurately, and avoid unsupported AC-4 spectrogram analysis.
- **Startup Compatibility**: Stop forcing the highest Android display mode during every cold start, avoiding OEM-specific crashes and unnecessary GPU load.
- **User-Facing Errors**: Replace raw `PlatformException` and backend details with concise, sanitized messages.
- **Metadata UI**: Keep Track Metadata headers readable in light themes and make the online source picker, preview, apply, and feedback flow consistent with the rest of the app.
- **Selection & Sheets**: Keep selection bars and modal sheets above the app navbar and make download-picker drag dismissal feel natural.
- **Database Upgrade**: Make playback-session migration safe when an older installation already contains the destination table.

### Improved

- **Now Playing**: Smoother track transitions, consistent custom action sheets, better synced-lyrics positioning, and aligned play/preview controls and hitboxes.
- **Responsive UI**: More consistent search fields, settings groups, page headers, modal sheets, empty/error states, and collection selection behavior, with improved tablet widths and short-screen setup/tutorial layouts.
- **Download Performance**: Faster duplicate checks for large playlists, fewer native-widget updates, reduced progress/session write churn, and safer HTTP Range recovery.
- **Library Performance**: Batched history/index updates, fewer rebuilds during scans, lazy duplicate loading, cached MusicBrainz lookups, and quality probes that avoid unnecessary SAF copies.
- **Extension Security**: Verify decentralized package integrity, isolate bad registry checksums, anchor URL handlers to their declared hosts, and enforce `minAppVersion` and required runtime features.
- **Dependencies**: Updated Flutter, Go, FFmpeg, Android notification, and supporting native dependencies.

---

## [4.8.0] - 2026-07-24

### Added

- **Tablet & Landscape UI**: Navigation rail, landscape Now Playing, clamped layouts for track lists, dialogs, sheets, settings, queue lists, and the setup wizard, with adaptive selection-card columns.
- **Playback Volume Normalization**: ReplayGain/R128 volume normalization for the built-in player (Library > Playback, off by default).
- **Concurrent Downloads**: Support up to 3 simultaneous downloads.
- **Download Resume**: Interrupted downloads resume via HTTP Range/If-Range instead of restarting from zero.
- **Lost Folder Access Recovery**: Detects a lost SAF grant and offers folder re-selection.
- **Native Tag Editors**: New native MP3 ID3v2, Ogg/Opus Vorbis comment, and M4A ilst tag editors — metadata edits for these formats no longer need FFmpeg.
- **Shared-Element Transitions**: Hero covers fly from search/recents to detail screens, the player expands from the mini player with drag-to-dismiss, and skeletons crossfade into content.
- **Player Gestures**: Swipe the mini player away to stop playback.
- **Convert Options**: Optionally retain original files after conversion, and support same-format lossless re-encoding.
- **Quality Variants**: Downloads preserve quality variants, named by measured quality.
- **Explicit Badge**: Explicit tracks show an [E] badge.
- **iOS Verification**: Extension verification and OAuth run through ASWebAuthenticationSession.
- **Forced Update**: Force update when 3 or more stable releases behind.
- **Display**: Requests the highest display refresh rate on Android; fluid bouncing scroll physics on capable devices; shimmer skeletons for home feed and artist screens.
- **Hero Animation Toggle**: Setting to disable Hero animations.
- **Network Hardening**: DNS-over-HTTPS fallback and download retry hardening.

### Fixed

- **Safer File Writes**: All SAF and direct-mode downloads are staged then atomically promoted with fsync; FLAC, M4A, and AC-4 tags are written atomically; fixed the endless FLAC-write failures on misnamed files.
- **Native Worker Reliability**: Recovers from dead runs, keeps batches and retries intact across races, never deletes a published download over bookkeeping failures, and flushes queue persistence when the app is backgrounded.
- **Download History**: Persisted and reconciled reliably; completed downloads bridge into the library; library records persist before download completion.
- **Playlist Import Order**: Imported playlists keep their track order (#482).
- **Playback**: No auto-resume after an audio interruption while backgrounded; stale playback and SAF temp files cleaned up.
- **M4A Metadata**: stco/co64 chunk offsets shift correctly when the ilst tag resizes.
- **Extensions**: Data directory removed on uninstall, storage/credential writes serialized across runtimes, stale pending auth challenges expire, package and runtime lifecycle hardened, bounded file reads and cookie state.
- **Localization**: Deezer requests send Accept-Language so names follow the app language.
- **arm32 Stability**: Built with Go 1.26.5 for aligned cgo frames.
- **CSV Import**: Use State's context instead of a stale parameter (#460) — thanks @A831ARD0.

### Improved

- **Broad Performance Pass**: Streaming tag rewrites for Ogg and M4A, streamed PCM analysis, SAF scan results spill to disk, Go heap and image caches released on memory pressure, per-extension goja runtime pool, incremental queue persistence and ISRC index, byte-capped cover disk cache, TTL/ETag-cached update checks, gzip and TLS session resumption, backdrop blur gated by device capability, incremental DB auto-vacuum.
- **Codebase Health**: Large-scale deduplication across screens, providers, and the Go backend; dead code paths removed.

### Changed

- **Graduated from Beta**: Native download worker and Backup & Restore are now stable.
- **Terminology**: Extension "store" renamed to "repo" across all layers.

---

## [4.7.1] - 2026-07-02

### Added

- **Full Extension Metadata Embedding**: Full metadata and cover are embedded after extension downloads.
- **Lossless Conversion Options**: Dither and resampler options.
- **Verification Browser Preference**: Choose in-app or external browser for extension verification, with manual verification help when browser launch fails.

### Fixed

- **Convert Sheets**: Draggable and scroll-controlled bottom sheets.
- **Verification**: Defaults to the in-app browser first; native worker verification hands off to the interactive queue; signed-session auth bootstraps and clears pending state correctly.
- **AC-4**: Truncated sample entries are rejected safely.

---

## [4.7.0] - 2026-07-01

### Added

- **New Playback Experience**: Rebuilt built-in player with media integration, reorderable up-next queue, and playback stability fixes.
- **Track Previews**: Play short preview snippets from track lists.
- **Motion Artwork**: HLS motion-artwork header banners (Apple Music style) and audio-quality badges.
- **Backup & Restore (Beta)**: Settings, download history, library, and installed extensions.
- **Lossless Conversion Caps**: Cap bit depth/sample rate on lossless conversion, including album batch convert.
- **ReplayGain**: Opus R128 gain tags.
- **AC-4 Passthrough**: Download support for AC-4 streams.
- **Queue**: Tap a failed download to view its error details.
- **Filename Placeholders**: `{playlist_position}` placeholder.
- **Playlist Folders**: Rename action.
- **Network Setting**: Opt-in allow local/private network access.

### Fixed

- **Verification**: Retries tracked per service; signed session files scoped by endpoint and app context; early abort in fallback.
- **Lyrics**: Provider priority synced to backend, improved fallback and health handling.
- **Metadata**: Oversized cover art capped, QuickTime/MP4 tag support, native M4A ISRC/label writes, all edited fields read back from file.
- **Navigation**: Tapping an artist name navigates to the correct artist.
- **Compatibility**: Impeller disabled on Sony audio players and Vivante GPUs.
- **Fallback Quality**: Actual output format detected from audio codec; requested quality honored when the fallback provider recognizes it.

### Improved

- **Performance**: Optimized queue/library pagination, counts, scan, and extension runtime.

---

## [4.6.0] - 2026-06-14

### Added

- **WAV & AIFF Support**: Full metadata support with a settings-style metadata menu.
- **LyricsPlus Provider** and **ReplayGain batch scanning**.
- **French & German Locales**.
- **UI Polish**: Blurred backdrop playlist headers, frosted translucent bottom navbar, active downloads shown inside the library grid, actual lyrics source shown in metadata.

### Fixed

- **Downloads**: Selected provider honored when it equals the track source; fallback provider requests its own highest quality; iOS background task handling.
- **UI**: High-res cover in the track metadata header, centered modals on large screens, modernized edit-metadata and convert sheets, predictive-back page transition override.

### Removed

- **Concurrent Download Option**: Removed during the playback rework (returned in 4.8.0 with proper support).

---

## [4.5.6] - 2026-06-02

### Added

- **Cross-Extension Sharing**: Rebuilt sharing and queue controls; polished search empty state.

### Fixed

- **Sharing & Fallback Routing**: Cross-service sharing aligned with fallback routing.
- **Metadata**: Stricter matching, `embedLyrics` setting respected, improved Apple Music lyrics; album-only autofill and placeholder re-enrich regressions resolved.
- **Downloads**: Hardened error handling and re-enrich sidecars.
- **iOS**: Deployment target aligned for the file picker.

---

## [4.5.5] - 2026-05-15

### Added

- **5 New Lyrics Providers**.
- **Enhanced Audio Analysis**: Loudness, clipping, and spectral cutoff metrics, with rescan support after a cached result.
- **AAC Support**: AAC conversion and lossy download target.
- **Apple Music Word-Synced Lyrics**: Toggle for eLRC word sync.
- **Launch Announcements**: Remote-config announcements shown on app start.
- **History**: Codec format and bitrate persisted in download history.
- **MP4 Codec Detection**: FLAC/ALAC/EAC3/AC3/AC4 detected inside MP4 containers.
- **Library**: Scroll-to-top and scroll-to-bottom quick buttons.

### Fixed

- **No Fake Lossless**: Codec probes prevent lossy-to-lossless upscale conversions in every branch.
- **MP3 Lyrics**: Embedded via ID3v2.3 USLT frame.
- **FLAC**: Native muxer forced when decrypting to .flac output; native handling fixes.
- **SAF**: Extension-agnostic `.partial` staged filename.

---

## [4.5.1] - 2026-05-08

### Fixed

- **Native Worker**: Avoids the Android binder payload limit.
- **Extensions**: Missing-extension state shown for returning users.
- **Downloads**: `dataSync` foreground service type declared; default quality settings restored.
- **UI**: Settings editor white screens fixed; library search stabilized.

---

## [4.5.0] - 2026-05-06

### Changed

- **All Built-in Download Providers Retired**: Tidal, Qobuz, and Deezer now live as extensions with isolated runtimes. Install them from the Store to keep downloading.
- **Settings Reorganized**: Split into focused pages — thanks @Amonoman.

### Added

- **Android Native Download Worker (Experimental)**: Downloads continue reliably in the background.
- **Favorite Artists Collection**.
- **Extension Service Health**: Health indicators for extension services.
- **Download Deduplication Setting** — thanks @Amonoman.
- **New Look**: Google Sans Flex font and monochrome icon support.
- **Extension APIs**: `skip_fallback` capability, download dedup/ISRC/lyrics APIs, generic provider resolution, progress phases.
- **Metadata**: MusicBrainz album artist fallback; instrumental lyrics heuristic; audio duration exposed.
- **Home Feed**: Can be disabled.

### Fixed

- **iOS**: Security-scoped bookmarks for download directory persistence.
- **SAF**: Filenames and directory segments truncate safely at UTF-8 boundaries.
- **Native Worker**: Metadata embedding, notification progress, and history schema sync.
- **Localization**: Missing Crowdin locale variants mapped; unsupported locales fall back to English.

### Improved

- **Database-Backed Pagination**: Queue tab and local library migrated from in-memory lists to paginated database queries — much lower memory use on large libraries.
- **Performance**: Delta-mode native worker snapshots, reduced bridge/UI churn, improved queue resilience.

---

## [4.3.1] - 2026-04-14

### Added

- **Extension Output Control**: `preserveNativeOutputExtensions` capability; M4A converts to FLAC when the extension doesn't prefer native M4A output; extension download metadata carried through the host pipeline.

### Fixed

- **Container Handling**: `.mp4` treated as alias for `.m4a` throughout the download pipeline; `OutputExt` reset on extension→extension and extension→built-in fallback.
- **Provider Choice**: User's provider choice respected over source extension priority.
- **Tidal Metadata**: Copyright and album artist improved; DATE/YEAR tag sync fixed.

---

## [4.3.0] - 2026-04-13

### Added

- **Artist Search Filter** and normalized search filter handling.
- **Default Search Tab Preference**.
- **Native M4A ReplayGain** tag writing and SAF picker error handling.
- **Download Cancel**: Propagates to extension HTTP requests.

### Changed

- **Deezer Search via Extension**: Search flow moved out of the core app.
- **Extension Manifest**: `author` field removed.

### Fixed

- **iOS**: Extension OAuth callback handled.
- **M4A**: Existing metadata preserved during embed; ALAC quality parsing improved.
- **Extensions**: Shared link handling stabilized; genre falls back to extra metadata.

---

## [4.2.2] - 2026-04-06

### Added

- **Configurable Extension Download Fallback**.

### Changed

- **Deezer is now an Extension**: Moved from built-in service to installable extension.

### Fixed

- **Metadata**: Downloaded metadata persisted, re-enrich matching aligned with autofill, composer preserved across Qobuz and history, flat singles output preserved for extension releases.

---

## [4.2.1] - 2026-04-04

### Added

- **Metadata Enrichment**: Composer and track totals.

### Fixed

- **Crash Fix**: Stale audio service manifest entries removed (crashed on some devices).
- **Stability**: Hardened gomobile extension bindings, M4A cover retention, local convert format and library entries preserved, embedded metadata details preserved.

---

## [4.2.0] - 2026-04-04

### Added

- **ReplayGain Scanning** and APEv2 tag support.
- **Singles/EP Filename Format**: Separate format setting (#271).
- **Bulk Re-enrich Field Selection**: Choose which fields to update.
- **Resolve API**: With SongLink fallback.
- **Extension API**: `skipLyrics` manifest field; additional search/metadata API with separate rate limiting.

### Fixed

- **Multi-Artist Tags** (#288).
- **Qobuz 401 Errors**: API calls routed through an authenticated gateway.
- **Metadata**: Missing track/disc numbers from search downloads, ISRC validation to prevent ID leakage, label/copyright resolved from file metadata.
- **UI**: System navigation bar matches app theme.

### Improved

- **UI Smoothness**: Memoization, compute isolates, SQL-backed playlist picker, viewport-aware image caching.
- **Performance**: Incremental queue lookups, async cover cleanup, native JSON decoding on iOS.

### Removed

- **Legacy API Clients**: Including the Yoinkify fallback and an unused lyrics provider.

---

## [4.1.3] - 2026-03-30

### Added

- **Artist Tag Mode**: Setting with split Vorbis support.
- **Search & Filters**: Metadata filters and extended sort options; Qobuz album-search fallback; stable cover cache keys.

### Fixed

- **Samsung SAF Library Scan**, Qobuz album cover, and M4A metadata save.

---

## [4.1.2] - 2026-03-29

### Added

- **Batch Progress Dialog**: Replaces snackbars for batch operations.
- **Library**: Haptic feedback when swiping tabs; play button on playlist/library track tiles.

### Fixed

- **Extension Quality**: Tidal quality options used as fallback; DEFAULT quality normalized to prevent API failures.
- **ALAC**: `attached_pic` disposition for cover art embedding.
- **Downloads**: `START_NOT_STICKY` prevents DownloadService auto-restart.

### Improved

- **Track Matching**: Scoring-based ReEnrich selection; Spotify URLs routed through extensions.

---

## [4.1.1] - 2026-03-27

### Added

- **Extension Download Progress**: Byte-level progress tracking.
- **Spectrogram Cache**: Cached as PNG for instant loading on subsequent views.

### Fixed

- **UI**: Artist skeleton polish; SpectrogramView null crash when loading from PNG cache.
- **SAF**: `artist_album_flat` case added to relative output dir builder.

---

## [4.1.0] - 2026-03-26

Version numbering returns to 4.x, continuing from the 3.x rollback in 3.7.0.

### Added

- **Audio Quality Analysis**: Analysis widget with cached results.
- **Smart Service Selection**: Recommended download service auto-selected based on content source.
- **Search Result Sorting**.

### Changed

- **YouTube Downloads**: Extracted to the YouTube Music extension.

### Fixed

- **UI**: Skeleton visibility and artist header in light mode, store URL input flash on startup, unintended home reset on tab switch, embedded cover refresh.
- **Metadata**: Hi-res cover art for Tidal/Qobuz, album metadata override, FLAC metadata fallback for mismatched files, USLT lyrics detection.
- **Navigation**: Tidal/Qobuz items from Recent Access open built-in screens.

### Improved

- **Startup**: Lazy extension VM init and incremental startup maintenance.
- **Deezer Resolution**: Uses Tidal/Qobuz metadata; Qobuz skips SongLink when ISRC is already available.

---

## [3.9.0] - 2026-03-25

### Added

- **Built-in Tidal/Qobuz Search**: With a recommended service picker and a built-in search provider setting.
- **Home Feed Provider Setting**.
- **Tidal HIGH Restored**: AAC 320kbps lossy quality option (#242).
- **Full M4A Tag Engine**: Read engine with atom path fallback, metadata/cover embed across all screens, and library scan support.
- **Playlist Source Folders**: `createPlaylistFolder` setting for playlist folder prefixes.
- **Resilient Artist Matching**: Diacritic folding for loose artist name matching.

### Fixed

- **Localization**: Crowdin locale files consolidated, ICU plural warnings fixed.

---

## [3.8.8] - 2026-03-18

### Added

- **Tidal ISRC & Metadata Search**.

### Changed

- **Lyrics Providers**: Migrated to Paxsenix endpoints.

### Fixed

- **Extension Download Reliability** and Qobuz API integration.
- **Stability**: Library scan IDs, pause queue behavior, and a scan race condition.

---

## [3.8.7] - 2026-03-17

### Fixed

- **Queue**: Active downloads properly stop when pausing; queue-as-FLAC hides when all selected tracks are already FLAC and skips FLAC tracks from selection.
- **Downloads**: Already-downloaded tracks skipped in library folder download-all; Spotify track availability resolution improved.
- **Covers**: Deezer and Tidal cover art upgraded to max quality.
- **Library**: Auto-scan cooldown honored.

---

## [3.8.6] - 2026-03-16

### Added

- **Local Library Auto-Scan** option.

### Fixed

- **Re-downloads**: Tracks converted to a different format are no longer re-downloaded.
- **iOS**: Folder picker delayed until sheet dismiss; Afkar hosts updated.
- **UI**: Double horizontal padding removed in the store tab.

---

## [3.8.5] - 2026-03-16

### Added

- **FLAC/ALAC Bidirectional Lossless Conversion**.
- **Selective Auto-Fill**: Pick fields to auto-fill from online in the Edit Metadata sheet, with improved track resolution.
- **FLAC Redownload Queue**: Queue FLAC redownloads for local library tracks.
- **Opus 320kbps Quality** (Tidal HIGH tier removed; restored in 3.9.0).
- **Bulk Playlist Download**: Download multiple selected playlists — thanks @ViscousPot.
- **Playlist Import**: Playlist name auto-filled during import — thanks @ViscousPot.
- **Qobuz Afkar API Provider**: With request metadata preferred for consistent album grouping.

### Fixed

- **Wrong-Track Protection**: Resolved Tidal/Deezer tracks are verified against the download request before downloading.
- **Download All**: Skips already-downloaded tracks for albums and playlists.
- **Various Artists**: Album-level artist used instead of the first track's artist.
- **M4A/ALAC**: Cover art extracted for conversion, embedded lyrics detected, metadata and cover preserved in ALAC/M4A→FLAC conversion.
- **Batch Convert**: Target formats filtered by source formats.

---

## [3.8.0] - 2026-03-14

### Added

- **Qobuz & Tidal Metadata Search**: Built-in metadata search providers with priority-based unified search, full metadata API, URL parsers, and store support.
- **Auto-Enrich for Extension Downloads**: Metadata is automatically enriched.
- **Store Registry URL Management**: With iOS handler support and a cleaner store UI.
- **Provider Priority**: Deezer entry added to the priority UI.

### Fixed

- **Tidal**: Track resolution and playlist owner info.
- **iOS**: Stale built-in Spotify bridge handlers removed.

### Improved

- **Performance**: Optimized polling, progress caching, staggered warmup, snapshot-based library scan, SAF metadata reading, CUE sibling resolution, and startup initialization.
- **Localization**: Hardcoded strings replaced with l10n keys across 13 screens.

---

## [3.7.2] - 2026-03-07

### Changed

- **Amazon Music is now an Extension**: Amazon Music has been moved from a built-in service to a separate installable extension. Install the "Amazon Music" extension from the Store to continue using it.

### Fixed

- **Deezer Downloads Timing Out**: Deezer downloads were failing with "context deadline exceeded" on larger files. Now uses the proper download timeout, matching Tidal and Qobuz.
- **iOS Local Library Scan Fails**: Local library scanning was failing on iOS because the app lost access to user-picked folders after the FilePicker session ended. Implemented iOS security-scoped bookmark system:
  - When a library folder is picked on iOS, a security-scoped bookmark is created and persisted in settings (`localLibraryBookmark`)
  - Before each scan, the bookmark is resolved and security-scoped access is started; access is released in `finally` block after scan completes
  - `cleanupMissingFiles` also activates the bookmark before checking file existence on iOS
  - New `AppDelegate.swift` method channel handlers: `createIosBookmarkFromPath`, `startAccessingIosBookmark`, `stopAccessingIosBookmark`, `resolveIosBookmark`
  - New `PlatformBridge` methods: `createIosBookmarkFromPath()`, `startAccessingIosBookmark()`, `stopAccessingIosBookmark()`
  - All scan call-sites (Library Settings, Queue tab, Local Album screen) now pass the iOS bookmark to `startScan()`

### Added

- **Amazon Music Extension**: Available in `extension/Amazon-SpotiFLAC/` — same functionality as before, now as an installable extension.
- **Accessibility Tooltips**: Added localized tooltips to all `IconButton` and `PopupMenuButton` widgets across the entire UI for screen reader and long-press discoverability
  - Back buttons use `MaterialLocalizations.backButtonTooltip`
  - Close buttons use `MaterialLocalizations.closeButtonTooltip`
  - Menu buttons use `MaterialLocalizations.showMenuTooltip`
  - Search buttons use `MaterialLocalizations.searchFieldLabel`
  - Contextual actions use descriptive labels: "Play track", "Dismiss", "Clear search", "Change folder", "Refresh"
  - Screens affected: Album, Artist, Playlist, Downloaded Album, Local Album, Home, Search, Queue, Library Playlists, Library Tracks Folder, Setup, Tutorial, Track Metadata, Store, Extension Store Details, and all Settings sub-pages (About, Appearance, Cache Management, Donate, Download, Extensions, Extension Detail, Library, Log, Options, Provider Priority)
- **Semantics Wrappers**: Added `Semantics` widgets to interactive elements that previously had no accessibility information
  - Album tiles in Artist screen: announces selection state and album name
  - Recently downloaded track tiles in Home tab: announces track name and artist
  - Explore items (albums/artists/playlists) in Home tab: announces item type and name
  - Color palette picker in Appearance settings: announces selected state and color hex value
  - Download button demo in Tutorial screen: added `ExcludeSemantics` on icon to prevent duplicate screen reader announcements
  - Queue tab playlist cards: announces playlist name and item count
  - Queue tab downloaded album cards: announces album name, artist, and track count
  - Queue tab local album cards: announces album name, artist, and track count
  - Queue tab play button on completed downloads: announces track name and artist with `ExcludeSemantics` on icon
  - Queue tab download status indicators: "Finalizing download", "Download completed", "Downloaded file missing" labels with `ExcludeSemantics` on icons

### Improved

- **Code Formatting**: Reformatted and corrected indentation across multiple files to comply with Dart style guidelines
  - `extension_detail_page.dart`: Fixed `SliverAppBar` and all subsequent slivers indentation (was 2 spaces short)
  - `log_screen.dart`: Fixed `SliverAppBar` indentation alignment
  - `donate_page.dart`: Reformatted ternary expressions and `_cr` function body
  - `library_tracks_folder_screen.dart`: Minor line-break formatting

---

## [3.7.1] - 2026-03-06

### Added

- **Deezer Download Service**: Deezer is now available as a built-in download service (FLAC CD Quality).
- **Smarter YouTube Downloads**: If the YouTube Music extension is installed, the app now uses it first to find the correct song — more accurate than SongLink, especially for new releases.
- **Songs-Only Search Filter**: YouTube Music extension search now filters results server-side, so you only get actual songs — no music videos or covers mixed in.
- **Qobuz Squid.wtf Fallback**: Added Squid.wtf as an additional Qobuz download provider.
- **Qobuz Search Fallback**: If Qobuz API search returns nothing, the app now tries the Qobuz web store as a backup to find the track.
- **Better ISRC Lookup**: Tracks can now be resolved via ISRC even without a Spotify ID, using Deezer as an intermediary.

### Fixed

- **Download Queue Stability**: Fixed duplicate queue item IDs, cancel not working reliably, and "Clear All" not properly stopping active downloads.
- **Queue Restore on Restart**: Duplicate or broken queue item IDs are now auto-fixed when the app restarts.

### Changed

- **Update Checker**: The app can now detect updates across all versions, not just within the same major version.
- **Localization Cleanup**: Cleaned up and consolidated translation files across all 13 supported languages.

---

## [3.7.0] - 2026-03-04

Hey everyone, thank you so much for sticking with SpotiFLAC Mobile.

Starting from this release, we're rolling the version back from **v4.x to v3.x**.

### Removed

- **Internal Audio Player** — Removed `just_audio`, `audio_service`, and `audio_session` dependencies entirely. The internal playback engine (smart queue, media notification, shuffle/repeat, lyrics sync, prefetch, playback state persistence) has been completely removed. Playback now delegates to the system's external player.
- **PlaybackItem Model** — No longer needed without internal playback.
- **MiniPlayerBar Widget** — Removed the in-app mini player UI.
- **Media Notification Controls** — Removed notification drawables (`ic_stat_favorite`, `ic_stat_favorite_border`) and the `keep.xml` resource file.
- **Player Mode Setting** — The `playerMode` setting has been removed since external player is now the only mode.
- **Online Playback Feature** — Online streaming mode, DASH pipeline, and related components introduced in v4.0.0 are gone from the main branch.

### Changed

- **MainActivity** now extends `FlutterFragmentActivity` directly (previously `AudioServiceFragmentActivity`).
- **PlaybackController** simplified from ~1200 lines to ~87 lines — now only resolves local file paths and opens them via external player.
- **ProGuard rules** cleaned up — removed audio_service/just_audio/audio_session rules.
- **Qobuz** migrated to MusicDL API (Thanks @Ruubiiiii for Hosting the API).

### Note
There are three main reasons behind this decision:

   1. **Respecting the API providers** — After giving it some thought, we realized that the streaming feature was indirectly hurting the API providers who have been generous enough to make their services available. They already offer streaming directly on their own websites, and it only feels right to direct streaming usage back to their platforms.

   2. **Long-term sustainability** — We want SpotiFLAC to be around for as long as possible. Keeping certain features in the app could attract unwanted attention and put the project's continued existence at risk. Removing them is a proactive step to keep things running smoothly for everyone.

**Still want online playback? Check out these services:**
- [DabMusic](https://dabmusic.xyz)
- [SquidWTF](https://tidal.squid.wtf)

Thank you for your understanding and continued support. This decision was made to ensure the long-term sustainability of the app and to respect the ecosystem that has been supporting SpotiFLAC all along. You guys are the best, and we truly appreciate each and every one of you!

---

## [3.6.0] - 2026-02-19

### Added

- **Library Tab Redesign**: Wishlist, Loved, and individual Playlist collections now appear as unified list/grid items in the "All" tab alongside tracks, replacing the old "My Folders" horizontal card section
- **Drag-and-Drop Track Categorization**: Long-press-drag tracks onto playlist items to add them to that playlist; when multiple tracks are selected and one is dragged, all selected tracks are added to the target playlist
  - Drag feedback widget displays multi-select count badge
- **Playlist Multi-Select Deletion**: Long-press playlists to enter selection mode, select multiple playlists, and batch-delete all selected at once via a dedicated selection bottom bar
- **Track Categorization System**: Tracks added to any playlist are automatically hidden from the main tracks list; removing a track from a playlist or deleting the playlist makes the track reappear — no actual file deletion ever occurs
- **Create Playlist Button**: New "+" `TextButton.icon` in Library tab header with dynamic theme colors, replacing the old "Select" button
- **Track Options Bottom Sheet**: Rewrote `TrackCollectionQuickActions` from inline action buttons to a single styled bottom sheet with track header (cover, title, artist), divider, and option tiles matching `DownloadServicePicker` visual style
- **Library Tracks Folder SliverAppBar**: Wishlist, Loved, and Playlist detail screens now feature a collapsible SliverAppBar with cover art (45% viewport height, parallax, gradient overlay), mode-specific icons (bookmark/heart/queue_music), title, and track count badge
- **Custom Playlist Cover Images**: Users can set custom cover images for playlists via long-press menu or camera icon in SliverAppBar
  - Covers stored locally in app support directory with priority: custom cover > first track URL > icon fallback
  - Cover options bottom sheet with change/remove actions
  - Playlist list screen shows cover thumbnails
- **Long-Press Context Menus**: Track tiles in library folders and playlist list items now use long-press for styled bottom sheet context menus instead of trailing icon buttons, matching platform conventions
- **Wishlist Quick Download**: Tapping a track in Wishlist opens quality picker (respects "Ask quality before download" setting) and starts download
- **Playlist Track Playback**: Tapping a downloaded track in a Playlist opens it in the device's external music player via `openFile()` with file existence check
- **Collapsible AppBar on Playlist List Screen**: Playlist list screen now uses a collapsible SliverAppBar matching Settings sub-page style (animated title size 20→28px, animated left padding 56→24px) for visual consistency
- **`UnifiedLibraryItem.collectionKey` Getter**: Efficient playlist membership checking without constructing a full `Track` object
- **Multi-select Share**: Share multiple downloaded/local tracks at once from the selection bottom bar
  - Supports SAF content URIs via native `ACTION_SEND_MULTIPLE` intent
  - Supports regular file paths via SharePlus
  - Available in Downloaded Album, Local Album, and Queue tab screens
- **Multi-select Batch Convert**: Convert multiple selected tracks to MP3 or Opus in one operation
  - Bottom sheet UI with format (MP3 / Opus) and bitrate (128k / 192k / 256k / 320k) selection
  - Full SAF support: copies to temp, converts, writes back, deletes original, updates history
  - Progress and result snackbar feedback during conversion
  - Available in Downloaded Album, Local Album, and Queue tab screens
- **Native `shareMultipleContentUris`**: New Android `ACTION_SEND_MULTIPLE` handler in `MainActivity` for sharing multiple SAF content URIs
- **Localization**: Added selection share/convert strings to all 13 supported locales (`selectionShareCount`, `selectionShareNoFiles`, `selectionConvertCount`, `selectionConvertNoConvertible`, `selectionBatchConvertConfirmTitle`, `selectionBatchConvertConfirmMessage`, `selectionBatchConvertProgress`, `selectionBatchConvertSuccess`)
- **Localization**: Added library collection l10n keys (`trackOptionAddToLoved`, `trackOptionRemoveFromLoved`, `trackOptionAddToWishlist`, `trackOptionRemoveFromWishlist`, `libraryTracksUnit`, `collectionPlaylistChangeCover`, `collectionPlaylistRemoveCover`)
- **Global Network Compatibility Mode**: New Download settings toggle to help restricted/ISP-filtered networks
  - Applies to backend API requests (not SongLink-only)
  - Enables HTTP scheme fallback and optional insecure TLS behavior in one switch
  - Synced end-to-end across Flutter settings, platform channel (Android/iOS), and Go backend

### Changed

- **Removed "My Folders" Section**: Horizontal card section removed from Library tab header; collections are now inline items in the unified main list/grid
- **Playlist Subtitle Simplified**: Playlist items now show "N tracks" instead of "Playlist • N tracks"
- **Pinned App Bar on All Detail Screens**: `SliverAppBar` changed from `pinned: false` to `pinned: true` in 6 detail screens (album, downloaded album, local album, playlist, track metadata, library tracks folder) so the app bar stays visible when scrolling
- **Local Album Multi-select Action Updated**: Replaced batch `Share` action with batch `Re-enrich`
  - Local album selection bar now uses `Re-enrich` + `Convert` actions
  - Added batch re-enrich processing for local tracks (FLAC native path and MP3/Opus FFmpeg path, including SAF write-back flow)
  - After batch re-enrich completes, local library is refreshed via incremental scan so updated metadata appears in UI immediately
- **Queue Multi-select Local Action Updated**: Queue selection bar now switches the first action to `Re-enrich` when selected items are local-only
  - If selection contains downloaded or mixed items, action remains `Share`
  - Local-only selection now supports batch re-enrich with the same native/FFmpeg + SAF flow and auto-refreshes local library metadata after completion
- **SongLink Network Option Scope Expanded**: The previous SongLink compatibility path now routes through global network compatibility controls so all supported backend API clients can benefit under problematic networks
- **Removed Per-Track Action Buttons**: Album, playlist, home, artist, and search screens no longer show individual download/add buttons on each track tile; all actions accessed via `TrackCollectionQuickActions` bottom sheet
- **Loved SliverAppBar Always Shows Heart Icon**: Loved tracks folder always displays the heart icon as cover, never uses first track's cover art (like Spotify's Liked Songs)
- **Wishlist Long-Press Menu Conditional Actions**: "Add to Playlist" option only appears when the track is already downloaded
- **Loved Track Tap Disabled**: Tapping a track in the Loved folder performs no action (long-press for options only)
- **Removed Duplicate Create Playlist Button**: Removed `+` IconButton from playlist list screen AppBar since the FAB already serves the same purpose
- **`coverImagePath` Field on `UserPlaylistCollection`**: Model now supports nullable custom cover path with `copyWith` using `String? Function()?` pattern for explicit null assignment

### Fixed

- **Local Cover Path Handling**: All cover image renderers (Library tab, playlist detail screen hero cover, per-track tiles, options bottom sheet) now detect whether `coverUrl` is a URL or local file path and use `Image.file` for local paths instead of `CachedNetworkImage`
- **Empty Playlists Now Clickable**: Empty playlist items in Library tab can now be tapped to navigate to their detail screen
- **RenderFlex Overflow**: Fixed overflow in unified library item Row layout when track metadata text was too long
- **SAF FD Permission Denied on Tidal Downloads**: Fixed `failed to create file: open /proc/self/fd/*: permission denied` on some devices/providers
  - Android SAF bridge now hands off detached raw FD (`output_fd`) to Go instead of forcing procfs path reopen
  - Go output writer includes safer procfs fallback behavior for providers that reject truncate semantics
- **Batch Convert Lyrics Embedding Gap**: Batch convert in Downloaded Album, Local Album, and Queue now preserves/adds lyrics consistently like single convert
  - Reuses embedded lyrics when available
  - Falls back to sidecar `.lrc` when present
  - Falls back to online lyrics fetch and injects into conversion metadata when embedding is enabled

---

## [3.6.9] - 2026-02-17

### Added

- **YouTube Bitrate Presets**: YouTube bitrate selection now uses supported presets only
  - Opus: 128 / 256 kbps
  - MP3: 128 / 256 / 320 kbps
- **Go Test Coverage for YouTube Quality Parsing**: Added tests for supported-bitrate normalization behavior
- **Localization for YouTube Bitrate UI**: Added localized strings (EN/ID) for YouTube bitrate titles and labels

### Fixed

- **Cover Image Cache Clear Not Working**: Clearing "Cover image cache" now performs a full on-disk wipe, clears in-memory image cache, and reinitializes cache manager state
  - Prevents stale/orphaned cache files from keeping the same storage usage after clear
- **YouTube Queue Fallback Quality Mismatch**: Queue fallback now normalizes YouTube quality IDs so conversion paths use valid bitrate format IDs

### Changed

- **Default Lyrics Behavior**: `Apple/QQ Multi-Person Word-by-Word` is now OFF by default for new installs
- **Removed Dynamic YouTube Bitrate Mode**: Arbitrary values are now normalized to nearest supported Spotube preset across settings, picker, queue fallback, and Go backend parser
- **Lyrics Embedding Control**: Users can now disable the embedded-lyrics process from settings (`Embed Lyrics` off)

---

## [3.6.8] - 2026-02-14

### Added

- **Lyrics Source Tracking**: Track Metadata screen now displays the source of loaded lyrics (LRCLIB, Musixmatch, Netease, Apple Music, QQ Music, Embedded, or Extension)
  - New `getLyricsLRCWithSource` API returns lyrics with source metadata
  - Source badge appears below lyrics section in Track Metadata screen
- **Dedicated Lyrics Provider Priority Page**: Lyrics providers can now be configured from a dedicated settings page with full-screen reorderable list
  - Replaced inline bottom sheet with `LyricsProviderPriorityPage`
  - Cleaner UI with provider descriptions and priority ordering
- **Paxsenix Integration**: Added Paxsenix API as official lyrics proxy partner for Apple Music, QQ Music, Musixmatch, and Netease sources
  - Listed in About page and Partners page on project site
  - README updated with partner attribution

### Fixed

- **LRC Background Vocal Preservation**: Apple Music/QQ Music `[bg:...]` background vocal tags are now preserved during LRC parsing instead of being stripped
  - Background vocals attach to the previous timed line in exported LRC files
- **LRC Display Improvements**:
  - Inline word-by-word timestamps (`<mm:ss.xx>`) are stripped from lyrics display
  - Speaker prefixes (`v1:`, `v2:`) are removed for cleaner display
  - Multi-line background vocals converted to readable secondary vocal lines
- **Apple Music Lyrics Case Sensitivity**: Fixed `lyricsType` comparison to use case-insensitive matching for "Syllable" type

### Changed

- Track Metadata lyrics fetching now uses `getLyricsLRCWithSource` for consistent source attribution across embedded and online lyrics

---

## [3.6.7] - 2026-02-13

### Added

- "Advanced Filename Templates" - new placeholders for custom track/disc formatting and date patterns
  - `{track_raw}` and `{disc_raw}` - unpadded raw numbers
  - `{track:N}` and `{disc:N}` - zero-padded to N digits (e.g. `{track:02}` → `01`)
  - `{date}` - full release date from metadata
  - `{date:%Y-%m-%d}` - date formatting with strftime patterns
  - "Show advanced tags" toggle in Settings > Download > Filename Format to reveal these placeholders
- Low-RAM / ARM32-only device profiling - detects constrained devices at startup and reduces image cache (120 items / 24 MiB) and disables overscroll effects for smoother performance
- Responsive selection bar on artist screen - switches to compact stacked layout on narrow screens (< 430dp) or large text scale (> 1.15x)
- Quality picker dialog before downloading individual tracks from artist screen (when "Ask quality before download" is enabled)
- Project website with GitHub Pages deployment workflow
  - Mobile burger menu navigation for all site pages
- Go filename template test suite
- "Lyrics Provider" extension type - extensions can now provide lyrics (synced or plain text) via `fetchLyrics()` function
  - Lyrics provider extensions are called before built-in providers, giving extensions highest priority
  - New `lyrics_provider` manifest type alongside `metadata_provider` and `download_provider`
  - Shows "Lyrics Provider" capability badge on extension detail page
- "Lyrics Providers" settings - configurable provider cascade order and per-provider options
  - Reorderable provider list: LRCLIB, Musixmatch, Netease, Apple Music, QQ Music
  - Netease: toggle translated/romanized lyrics appending
  - Apple Music / QQ Music: multi-person word-by-word speaker tags
  - Musixmatch: selectable language code for localized lyrics
- "Documentation Search" - global search modal on all site pages
  - Opens with Ctrl+K / Cmd+K / `/` keyboard shortcuts on every page
  - Search button with bordered pill styling in desktop nav and mobile hamburger menu
  - On non-docs pages, search results navigate to the docs page at the matching section
  - Full keyboard navigation: arrow keys, Enter to select, Esc to close

### Fixed

- Fixed ICU plural syntax errors in DE, ES, PT, RU translations - incorrect `=1` clause was causing missing plural forms
- Fixed featured-artist regex incorrectly splitting on `&` character (e.g. "Simon & Garfunkel" was being split) - removed `&` from separator pattern
- Fixed `{date}` placeholder not working in filename templates - release date was not being passed to the template builder across all providers (Amazon, Qobuz, Tidal, YouTube, extensions)

### Changed

- Improved Go backend metadata handling - filename builder now supports fallback metadata keys and automatic type conversion for more robust template rendering
- Extension providers now pass full metadata set to filename builder (track, disc, year, date, release_date)
- Updated translations: added filename advanced tags strings (EN, ID), regenerated all locale dart files
- Updated app screenshot assets

---

## [3.6.6] - 2026-02-12

### Added

- "Filter Contributing Artists in Album Artist" setting - strips featured/contributing artists from Album Artist metadata tag
- Library scan notifications (Android and iOS) - shows progress, completion, failure, and cancellation status
- Collapsible "Artist Name Filters" section in download settings UI

### Fixed

- Fixed downloads not working on iOS - missing `downloadByStrategy` and `downloadFromYouTube` method channel handlers in AppDelegate.swift
- Fixed extended metadata (genre, label, copyright) lost during service fallback (e.g. Tidal unavailable, falls back to Qobuz) - Go backend now enriches metadata from Deezer by ISRC before download and preserves it through the fallback chain
- Fixed local library showing incorrect "16-bit" quality label for lossy formats (MP3, Opus) - now displays actual bitrate (e.g. "MP3 320kbps")
- Fixed inaccurate Opus/Vorbis duration calculation (e.g. 4:11 showing as 8:44) - now reads granule position from last Ogg page for precise duration
- Fixed MP3 duration/bitrate inaccuracy for VBR files - added Xing/Info and VBRI header parsing with MPEG2/2.5 bitrate table support
- Fixed Track Metadata screen showing scan date instead of file date for local library items
- Fixed SAF content URI paths displayed as raw `content://` strings in Track Metadata - now shows human-readable paths

### Changed

- Removed legacy iOS download handlers (`downloadTrack`, `downloadWithFallback`, `downloadFromYouTube`) - iOS now uses `downloadByStrategy` only
- Updated translations from Crowdin (all 14 languages)

---

## [3.6.5] - 2026-02-10

### Highlights

- **Audio Format Conversion**: Convert between FLAC, MP3, and Opus directly from Track Metadata screen with full metadata and cover art preservation
- **PC v7.0.8 Backend Merge**: Adopts several Go backend improvements from SpotiFLAC PC v7.0.8 including Amazon encrypted stream support, SpotFetch metadata fallback, and Qobuz API update
- **Amazon Music Re-enabled**: Amazon provider back in service with new API

### Added

- "Use Primary Artist Only" setting: strips featured artists from folder names (e.g. "Justin Bieber, Quavo" becomes "Justin Bieber") for cleaner folder organization
  - Supports separators: `, ` `;` `&` `feat.` `ft.` `featuring` `with` `x`
  - Available in Settings > Download > below "Use Album Artist for folders"
- Audio format conversion from Track Metadata screen
  - Convert between FLAC, MP3, and Opus formats (any direction)
  - Selectable bitrate: 128k, 192k, 256k, 320k
  - Full metadata and cover art preservation during conversion
  - Confirmation dialog before converting (original file deleted after)
  - SAF storage support: copies to temp, converts, writes back via SAF
  - Download history automatically updated with new file path
- Unified download request contract (`DownloadRequestPayload`) for all providers/flows
  - Includes full superset fields: lyrics mode, genre/label/copyright, provider IDs, SAF params, cover/quality settings
  - Added strategy flags in payload: `use_extensions`, `use_fallback`
- New Go unified router entrypoint: `DownloadByStrategy(requestJSON)`
  - Routing priority: YouTube service -> extension fallback -> built-in fallback -> direct service
- New Android method channel handler: `"downloadByStrategy"` -> `Gobackend.downloadByStrategy(...)`
- SpotFetch metadata fallback integration for Spotify-blocked regions
  - New backend client for `sp.afkarxyz.qzz.io/api`
  - Automatic fallback in Spotify metadata fetch path when primary source fails
- Lyrics extraction now supports MP3 (ID3v2) and Opus/OGG (Vorbis comments) in addition to FLAC
  - Includes heuristic detection of lyrics stored in Comment fields
- Edit Metadata now supports manual cover selection (pick/replace cover image) and embeds it into audio tags on save
- Save Lyrics now shows an immediate in-progress snackbar (`Saving lyrics...`) so users know the operation has started

### Changed

- Merged several Go backend improvements from SpotiFLAC PC v7.0.8: Amazon new API with encrypted stream/decryption support, SpotFetch metadata fallback for Spotify-blocked regions, multi-format lyrics extraction (MP3/Opus/OGG), Qobuz Jumo API update.
- Download queue execution now builds one payload and uses a single bridge entrypoint (`PlatformBridge.downloadByStrategy`) instead of branching into multiple bridge methods
- Dart `downloadByStrategy` now sends a single request to Go (`downloadByStrategy` channel); routing concern is centralized in Go backend
- Legacy Dart bridge methods (`downloadTrack`, `downloadWithFallback`, `downloadWithExtensions`, `downloadFromYouTube`) are now thin wrappers and marked `@Deprecated`
- Qobuz downloader updated to latest Jumo API contract (`/get` endpoint, required headers)
- Amazon download flow now returns `decryption_key` from Go and performs decryption in Flutter (local file + SAF paths)
- Amazon now uses the new `amzn.afkarxyz.qzz.io` API flow (ASIN-based track endpoint + legacy fallback) with encrypted stream support
- Amazon ASIN extraction rewritten with robust URL/query-param parsing and regex fallback
- Amazon provider re-enabled in download service picker and download settings (alongside Tidal, Qobuz, and YouTube picker flow)
- Track Metadata cover UI now refreshes from the embedded file after Edit Metadata/Re-enrich, so the displayed art matches actual file tags
- Edit Metadata cover section moved to the top of the form and now previews current embedded cover before replacement (plus selected replacement preview)
- Edit Metadata cover preview enlarged (120px to 160px) with shadow, side-by-side layout for current vs selected cover, and label repositioned below image

### Fixed

- Fixed lyrics mode "External .LRC" still embedding lyrics into metadata - `lyrics_mode` was not being sent to Go backend for single-service downloads and YouTube provider, causing Go to default to "embed"
- Fixed `flutter_local_notifications` v20 breaking changes - migrated all `initialize()`, `show()`, and `cancel()` calls from positional parameters to named parameters
- Fixed SAF duplicate folder bug: concurrent batch downloads creating empty folders with `(1)`, `(2)`, `(3)` suffixes - added synchronized lock to `ensureDocumentDir` in Kotlin with duplicate detection and cleanup
- Track Metadata lyrics section now hides "Embed Lyrics" when lyrics are already embedded in file, preventing redundant embed attempts
- Fixed lyrics embed path to support FLAC/MP3/Opus consistently (including SAF files) without forcing unsupported parser paths
- Inconsistent parameter parity across download paths
  - `downloadWithExtensions` now carries `copyright`
  - YouTube path now carries `embed_max_quality_cover` and metadata parity fields
- Inconsistent success response metadata between direct/fallback flows
  - Added shared Go response builder for `DownloadTrack` and `DownloadWithFallback`
  - Success responses now consistently include `genre`, `label`, `copyright`, and `lyrics_lrc`
- YouTube success response now also includes extended metadata fields (`cover_url`, `genre`, `label`, `copyright`) for parity with other providers
- Fixed `Save Lyrics` crash on Android (`java.lang.Integer cannot be cast to java.lang.Long`) by normalizing `duration_ms` channel argument as `Number -> Long`
- Fixed FLAC Re-enrich cover edge case where metadata could be written without cover when temp cover file creation failed; FLAC cover embed now uses in-memory bytes and verifies cover after write
- Fixed FLAC picture-block embed robustness by detecting image MIME via magic bytes (JPEG/PNG/GIF/WEBP) instead of relying on filename extension
- Fixed MP3/Opus metadata rewrite flows to preserve existing embedded cover when no new cover is available
- Fixed Library tab cover not updating after manual cover edit/re-embed for downloaded tracks
  - Queue/Library now prefers embedded cover art extracted from local files (not just cached `coverUrl`)
  - Added per-track extraction cache with file-modification invalidation so updated embedded art is reflected in Library
  - Extraction is now on-demand for edited tracks only (not full-library reload)
  - Returning from Track Metadata now refreshes cover cache only for the affected track
  - Cover refresh is now skipped when file modification time is unchanged, removing unnecessary flash when simply opening/closing metadata screen
- Fixed repeated cover preview extraction in Track Metadata screen (`track_cover_preview_*`) causing visible flash when reopening
  - Added in-memory preview cache keyed by file path so reopening metadata reuses existing preview without re-extract
  - Cache validation uses file modification time for filesystem paths; SAF paths are refreshed only after successful edit actions
  - Queue/Library now also compares SAF file last-modified (`getSafFileModTimes`) before refreshing embedded-cover cache
  - Preview cache key is now stable per track item (not volatile temp SAF path), eliminating false cache misses on SAF-backed files
  - Track Metadata no longer auto-extracts cover preview on every screen open; extraction now runs only after actual edit/re-enrich changes (or when explicitly forced)
- Track metadata edits/re-enrich now sync updated tags back into `downloadHistoryProvider` + SQLite history rows
  - Non-Library screens that read download history (Home/album/history views) now reflect updated title/artist/album/tags without manual rescan
  - Track Metadata back-navigation now returns an explicit update result after successful edits/re-enrich, enabling History-tab cover refresh fallback when SAF timestamps are unreliable

### Performance

- Configured Flutter image cache limits (240 entries / 60 MiB) and added `ResizeImage` wrappers for cover art precaching across all screens, reducing peak memory usage on cover-heavy pages
- Added LRU eviction to Deezer cache with configurable max entries per cache type (search/album/artist/ISRC) and periodic expired-entry cleanup to prevent unbounded memory growth in long sessions
- Download progress notifications are now normalized (2-decimal progress, 1-decimal speed, 0.1 MiB byte steps) and deduplicated by track/artist/percent/queue-count, reducing notification overhead during batch downloads
- Each queue item now uses a dedicated `ConsumerWidget` with per-item `.select()` instead of rebuilding the entire list on any item change; items are wrapped in `RepaintBoundary` for paint isolation
- Queue/Library search indexes are now built on-demand per item instead of upfront for all items, with bounded LRU caches (max 4000 entries)
- `copyWith` now preserves derived lookup indexes (ISRC map, track key set) when items list is unchanged, avoiding O(n) rebuild on every scan progress update
- Scan progress polling now compares values before calling `setState`, skipping unnecessary widget rebuilds when nothing changed
- Added in-flight flag to download progress and library scan polling to prevent concurrent timer callbacks from overlapping
- New `DownloadedEmbeddedCoverResolver` service replaces per-screen cover extraction logic with a shared bounded cache (160 entries), mod-time validation, and throttled refresh checks
- Multiple embedded cover change callbacks are now coalesced into a single frame via `addPostFrameCallback`, preventing redundant rebuilds
- Downloaded album screen now caches filtered/sorted track lists and reuses them when the source data reference is unchanged
- Home tab recent downloads now use single-pass aggregation instead of building full per-album lists, and store only IDs instead of full item objects for the clear-all action
- Removed duplicate `_downloadedSpotifyIds` Set and `_isrcSet` (both now use existing map lookups), removed unused `_isTyping` state in home tab
- Track cache pre-warming is now capped at 80 tracks per request to avoid excessive backend calls on large playlists
- About page contributor avatars now use `memCacheWidth`/`memCacheHeight` to decode at display size instead of full resolution
- Orphaned download cleanup now checks file existence in parallel (chunk 16) instead of sequentially
- Local library `findByTrackAndArtist` now uses O(1) map lookup (`_byTrackKey`) instead of O(n) linear scan
- Local library database load and SharedPreferences fetch now run in parallel
- Legacy mod-time backfill now uses chunked parallel `File.stat` (chunk 24) with per-chunk cancel check
- Downloaded album screen now caches disc grouping, sorted disc numbers, common quality, and embedded cover path with reference-identity invalidation
- Local album screen common quality is now computed once during cache rebuild instead of per-build
- Batch delete in album screens now uses O(1) map lookup (`tracksById`) instead of `.where().firstOrNull`
- Cache management page now fires all async init calls in parallel and uses chunked async directory deletion (chunk 24)
- Cover resolver preview file existence check is now throttled (2.2s interval) to reduce synchronous I/O in build path
- History and library database DELETE operations are now chunked (500 per batch) to stay within SQLite variable limits
- Library database `cleanupMissingFiles` now checks file existence in parallel (chunk 16) and deletes in batched SQL

### Security

- All logs (Go and Dart) now automatically redact Bearer tokens, access/refresh tokens, client secrets, API keys, and passwords using regex-based sanitization before storage
- Extension auth URLs are now validated for HTTPS-only, no embedded credentials, and no private/local network targets before opening
- Auth URLs in logs are summarized to scheme+host+path only (query params stripped) to prevent token leakage; token exchange error bodies are truncated and sanitized
- Extension HTTP requests now block URLs with embedded credentials (`user:pass@host`)
- Extension storage files changed from `0644` to `0600` (owner-only read/write)
- All SAF relative directory paths are now sanitized per-segment with `.`/`..` filtering; all user-provided file names pass through `sanitizeFilename()` before use
- Extension ID is sanitized before building download destination path
- Log export device info now shows Build ID and Security Patch level instead of masked Device ID

### Technical

- Centralized request serialization in `PlatformBridge` via shared invoke helper and unified payload model
- Go strategy router normalizes incoming service casing before dispatch
- Extension runtime: `customSearch` now passes query/options via VM globals instead of string interpolation, preventing parser edge cases on certain devices
- Extension runtime: JS panic handler now logs full stack trace for easier debugging
- `DownloadQueueLookup` expanded with `byItemId` map and `itemIds` list for O(1) queue item access from UI
- Non-error/non-fatal log entries are now skipped entirely (not just hidden) when detailed logging is disabled, reducing buffer growth and Go log polling overhead

### Removed

- Buy Me a Coffee references removed from donate page, FUNDING.yml, README, and all localization files (account suspended)

---

## [3.6.0] - 2026-02-09

### Highlights

- **YouTube Provider (Lossy)**: New download option via Cobalt API for tracks not available on lossless services
  - Opus 256kbps (recommended) or MP3 320kbps quality options
  - Full metadata embedding: cover art, title, artist, album, track/disc number, year, ISRC
  - Lyrics fetching from lrclib.net with embed and external .lrc support
  - Works as fallback when Tidal/Qobuz/Amazon downloads fail
- **Edit Metadata**: Edit embedded metadata directly from the Track Metadata screen (FLAC, MP3, Opus)
  - Editable fields: Title, Artist, Album, Album Artist, Date, Track#, Disc#, Genre, ISRC
  - Advanced fields: Label, Copyright, Composer, Comment
  - FLAC: native Go writer, MP3/Opus: FFmpeg-based writer
  - UI refreshes in-place after save without needing to re-open the screen
  - iOS and Android support

### Added

- Save Cover Art: download high-quality album art as standalone .jpg from track metadata screen
- Save Lyrics (.lrc): fetch and save lyrics as standalone .lrc file without downloading the song
- Re-enrich Metadata: re-embed metadata, cover art, and lyrics into existing audio files without re-downloading (FLAC native, MP3/Opus via FFmpeg)
- Re-enrich now supports local library items: searches Spotify/Deezer by track name + artist to fetch complete metadata from the internet, then embeds cover art, lyrics, genre, label, and all tags into the file
- YouTube download provider using Cobalt API with SongLink/Odesli integration for Spotify/Deezer ID → YouTube URL conversion
- SpotubeDL as fallback Cobalt proxy when primary API fails
- YouTube video ID detection for YT Music extension compatibility
- Parallel cover art and lyrics fetching during YouTube download
- Queue progress now shows "X.X MB" instead of "0%" for streaming downloads where total size is unknown (Cobalt tunnel mode)
- Full metadata pipeline for YouTube downloads: cover art, lyrics, title, artist, album, track#, disc#, year, ISRC

### Changed

- Removed Tidal HIGH (lossy AAC) quality option - use YouTube provider for lossy downloads instead
- Simplified download service picker by removing dead lossy format code
- Removed Amazon from download settings UI (now only used as automatic fallback)
- Cleaned up dead disabled-chip code in download service selector

### Fixed

- Fixed `error.api.youtube.login` by using YouTube Music URLs instead of regular YouTube URLs for Cobalt requests
- Fixed SongLink to prioritize `youtubeMusic` platform URL over `youtube` for Cobalt compatibility
- Fixed YouTube metadata not being overwritten by setting `DisableMetadata: true` in Cobalt requests
- Fixed ISRC validation in metadata enrichment flow - invalid ISRCs no longer trigger failed Deezer lookups
- Fixed YouTube metadata enrichment to work like other providers (SongLink Deezer ID extraction, proper metadata embedding)
- Go metadata parsers now read Composer, Comment, Label, Copyright from FLAC, MP3 (ID3v2.2/v2.3/v2.4), and Opus/OGG files
- Added proper COMM frame parser for ID3v2 (handles language code + description prefix correctly)
- Fixed Re-enrich Metadata failing on SAF storage files (`content://` URIs) - Kotlin now copies SAF file to temp, Go processes temp file, then writes back for FLAC or returns temp path for FFmpeg (MP3/Opus)
- Fixed Save Cover Art and Save Lyrics crashing on SAF-stored download history items - now saves to temp then writes to SAF tree via `createSafFileFromPath`
- Fixed `_getFileDirectory()` crash when called with `content://` URI by adding SAF guard
- Fixed `readAudioMetadata` Kotlin handler not handling SAF URIs - now copies to temp for reading
- Added metadata summary log in Re-enrich flow showing all fields before embedding (title, artist, album, track#, disc#, date, ISRC, genre, label)

---

## [3.5.3] - 2026-02-09

### Added

- CSV import flow now includes a new option: **Skip already downloaded songs** before enqueueing tracks
- Added regression test suite for cross-script matching behavior in Go backend (`go_backend/matching_test.go`)

### Changed

- CSV import confirmation dialog now supports filtering out tracks already present in download history (matched by Spotify ID and ISRC)
- CSV import enqueue feedback now reports added/skipped counts when duplicate downloads are skipped
- Home search now prioritizes **Recent Access** when search field is focused with empty input, even if old search results still exist in memory
- Search filter/result sections are now hidden while Recent Access mode is active to avoid stale-result overlap
- Recent Access now shows a localized empty-state message when no recent items are available
- Normalized collapsing AppBar top inset across iOS/Android so header height/animation stays visually consistent on Apple devices
- Storage & Cache UX improved: `Clear all cache` now preserves web/runtime cache by default (optional), with explicit warnings/actions for runtime cache resets
- Local library settings now include a display count for tracks excluded because they already exist in download history
- Responsive layout tuning applied across key screens to reduce hardcoded-height overflow issues on smaller devices

### Fixed

- Fixed false-positive cross-script matching in Qobuz/Tidal where unrelated titles/artists in different scripts could be incorrectly accepted
- Cross-script title/artist matching now requires transliteration-aware normalization and strict similarity checks instead of auto-accepting script differences
- Qobuz metadata fallback no longer scans all results when zero title matches are found; title verification is now required
- Qobuz metadata final validation now rejects results when title does not match expected track name
- Fixed Home search regression where Recent Access panel could disappear after previous searches
- Fixed Local Library card/layout crash caused by `Flex` usage under unbounded height constraints
- Hardened FFmpeg metadata embedding temp-file naming to prevent rare collisions during parallel downloads/fallback flows (Qobuz → Tidal) that could cause missing embedded metadata
- Fixed SAF external lyrics naming where some providers saved `.lrc` files as `.lrc.txt`; LRC export now uses neutral MIME to preserve `.lrc` extension

## [3.5.2] - 2026-02-08

### Performance

- Home tab search result sections are now virtualized with `SliverList` (lazy item build) instead of eager `Column` rendering, reducing frame drops on large result sets
- Home tab now narrows Riverpod subscriptions using field-level `select(...)` for search/provider state to reduce unnecessary full-tab rebuilds
- Search provider dropdown now watches only required fields (`searchProvider`, `metadataSource`, `extensions`) instead of full provider states
- Track row rendering in Home search now receives precomputed thumbnail sizing/local-library flags from parent to avoid repeated per-item provider watches
- Removed thumbnail `debugPrint` calls inside track row `build()` to reduce runtime overhead during scrolling/rebuilds
- Queue tab root subscription no longer watches full queue item list; it now watches only queue presence (`items.isNotEmpty`) to avoid full Library UI rebuilds on every progress tick
- Queue download header/list rendering has been isolated into dedicated `Consumer` slivers; header now watches only queue length (`items.length`) while item list watches queue item updates
- Queue filter/sort computations are now centralized and memoized per filter mode within a build pass (`all`/`albums`/`singles`), reducing repeated list transforms for chip counts and page content
- Selection bottom bar content is now computed only when selection mode is active, removing hidden-state heavy list preparation
- File existence checks in queue/library rows now use per-path `ValueNotifier` + `ValueListenableBuilder` updates instead of triggering global `setState`, reducing unnecessary whole-tab repaints

### Changed

- Replaced date range filter with sorting options in Library tab: Latest, Oldest, A-Z, Z-A
- Sorting applies to all views: unified items, downloaded albums, and local library albums
- Local library items now use file modification time (`fileModTime`) for sorting instead of scan time, providing more accurate chronological ordering
- Removed redundant manual "Export Failed Downloads" button from Library UI (auto-export setting in Settings is sufficient)
- Library filters (quality, format, source) now correctly apply to album tabs and update tab chip counts (All/Albums/Singles)

### Fixed

- Fixed local library scan crashing on Samsung One UI devices due to MediaStore URI mismatch in SAF tree traversal
- Added MediaStore URI fallback in SAF file reader: when SAF permission is denied for Samsung-returned MediaStore URIs, automatically retries using READ_MEDIA_AUDIO permission
- Hardened SAF scan with per-directory and per-file error handling: scan now skips problematic files instead of aborting entirely
- Added visited directory tracking to prevent infinite loops from circular SAF references
- Fixed metadata enrichment cascading failure after one queued download fails: metadata APIs (Deezer, SongLink, Spotify) now use isolated `metadataTransport` so failed download connections cannot poison metadata requests
- Added immediate connection cleanup on every download failure path (error response and exception), not only periodic cleanup every N downloads
- Fixed incremental SAF scan edge case where `lastModified()` failure could misclassify existing files as removed (`removedUris`)
- Fixed tracks marked "In Library" still showing active download button - download button now shows as completed (checkmark) for local library tracks across all screens (album, playlist, artist, home/search)
- Fixed FFmpeg M4A-to-FLAC conversion erroneously triggered on already-existing FLAC files when re-downloading duplicates via Tidal
- Fixed SAF download creating empty artist/album folders when re-downloading duplicate tracks; directory is now only created after confirming the file does not already exist

## [3.5.1] - 2026-02-08

### Performance

- Removed PaletteService (palette_generator) from all screens for faster navigation and reduced memory usage
- Album, Playlist, Downloaded Album, Local Album, and Track Metadata screens now use blurred cover art as header background instead of dominant color extraction
- Removed `palette_generator` dependency
- App startup now renders immediately (`runApp`) while service initialization runs asynchronously in eager init
- Main shell provider subscriptions now use field-level `select(...)` to reduce unnecessary rebuilds
- Settings persistence now uses single-flight + queued save coalescing to avoid redundant disk writes
- Progress polling cadence adjusted to 800ms for download queue, local library scan progress, and Go log polling
- Android foreground download service progress updates are throttled (change-based updates + 5s heartbeat)
- SAF history repair is now batched (`20` items per batch) and capped per launch (`60`) to reduce startup I/O spikes
- Incremental library scan now builds final item list in-memory instead of reloading from database
- Local cover images in queue/library use direct `Image.file` with `errorBuilder` instead of `FutureBuilder` existence check
- CSV parser `_parseLine` rewritten: correct escaped-quote handling, no quote characters in output
- Removed unused legacy screen files (`home_screen.dart`, `queue_screen.dart`, `settings_screen.dart`, `settings_tab.dart`)
- Incremental local library scan now merges delta results in-memory and sorts once, avoiding full-state reload churn
- Queue local cover rendering now uses direct `Image.file` + `errorBuilder` (removed repeated async file-exists checks)

### Added

- Auto-cleanup orphaned downloads on history load (files that no longer exist are automatically removed from history)

### Changed

- Removed legacy screen files that were no longer used after the tab/part refactor:
  - `lib/screens/home_screen.dart`
  - `lib/screens/queue_screen.dart`
  - `lib/screens/settings_screen.dart`
  - `lib/screens/settings_tab.dart`
- Concurrent download limit increased from `3` to `5` (settings clamp + Options UI chips now support `1..5`)
- Download queue now uses a single parallel scheduler path; `1` concurrency is handled as parallel-with-limit-1 (no separate sequential engine)
- Download queue now listens to settings updates in real-time so concurrency/output settings stay in sync while queue is active

### Fixed

- CSV parser now correctly handles escaped quotes (`""`) inside quoted fields during import
- Fixed dynamic concurrency update during active downloads: changing limit (e.g. `1 -> 3`) now schedules additional queued items without waiting current active item to finish
- Queue scheduler now re-checks capacity/queued items on short intervals to avoid blocking on long-running single active download

### Dependencies

#### Flutter
- `flutter_local_notifications` 19.x → 20.0.0 (breaking: all positional params converted to named params)
- `connectivity_plus` 6.x → 7.0.0
- `flutter_secure_storage` 9.x → 10.0.0
- Removed `palette_generator` dependency

#### Go
- `go-flac/go-flac` v1.0.0 → v2.0.4
- `go-flac/flacvorbis` v0.2.0 → v2.0.2
- `go-flac/flacpicture` v0.3.0 → v2.0.2
- Go toolchain 1.24 → 1.25.7

#### Android
- Android Gradle Plugin 8.x → 9.0.0
- Kotlin 2.1.x → 2.3.10
- `desugar_jdk_libs` → 2.1.5
- `kotlinx-coroutines-android` → 1.10.2
- `lifecycle-runtime-ktx` → 2.10.0
- `activity-ktx` → 1.12.3

#### CI/CD
- `actions/cache` v4 → v5
- `actions/checkout` v4 → v6
- `actions/setup-go` v5 → v6
- `actions/setup-java` v4 → v5
- `softprops/action-gh-release` v1 → v2
- GitHub artifact actions updated

---

## [3.5.0] - 2026-02-07

### Highlights

- **SAF Storage (Android 10+)**: Proper Storage Access Framework support for download destination (content URIs)
  - Select download folder via SAF tree picker
  - Downloads now write to SAF file descriptors (`/proc/self/fd/*`) instead of raw filesystem paths
  - Works around Android 10+ scoped storage permission errors
- **Modern Onboarding Experience**: Completely redesigned Setup and Tutorial screens

### Added

- Home feed disk caching via SharedPreferences for instant restore on app startup
- SAF display path resolver in native Android layer (converts tree URIs to readable paths)
- New settings fields for storage mode + SAF tree URI
- SAF platform bridge methods: pick tree, stat/exists/delete, open content URI, copy to temp, write back to SAF
- SAF library scan mode (DocumentFile traversal + metadata read)
- Incremental library scanning for filesystem and SAF paths (only scans new/modified files and detects removed files)
- Force Full Scan action in Library Settings to rescan all files on demand
- Downloaded files are now excluded from Local Library scan results to prevent duplicate entries
- Legacy library rows now support `file_mod_time` backfill before incremental scans (faster follow-up scans after upgrade)
- Library UI toggle to show SAF-repaired history items
- Scan cancelled banner + retry action for library scans
- Android DocumentFile dependency for SAF operations
- Post-processing API v2 (SAF-aware, ready to replace v1)
- Donate page in Settings with Ko-fi and Buy Me a Coffee links
- Per-App Language support on Android 13+ (locale_config.xml)
- Interactive tutorial with working search bar simulation and clickable download buttons
- Tutorial completion state is persisted after onboarding
- Visual feedback animations for page transitions, entrance effects, and feature lists
- New dedicated welcome step in setup wizard with improved branding

### Changed

- Download pipeline supports `output_path` + `output_ext` for Go backend
- Tidal/Qobuz/Amazon/Extension downloads use SAF-aware output when enabled
- Post-processing hooks run for SAF content URIs (via temp file bridge)
- File operations in Library/Queue/Track screens now SAF-aware (`open`, `exists`, `delete`, `stat`)
- Local Library scan defaults to incremental mode; full rescan is available via Force Full Scan
- Local library database upgraded to schema v3 with `file_mod_time` tracking for incremental scan cache
- Platform channels expanded with incremental scan APIs (`scanLibraryFolderIncremental`) on Android and iOS
- Android platform channel adds `getSafFileModTimes` for SAF legacy cache backfill
- Android build tooling upgraded to Gradle 9.3.1 (wrapper)
- Android build path validated with Java 25 (Gradle/Kotlin/assemble debug)
- SAF tree picker flow in `MainActivity` migrated to Activity Result API (`registerForActivityResult`)
- `MainActivity` host migrated to `FlutterFragmentActivity` for SAF picker compatibility
- Legacy `startActivityForResult` / `onActivityResult` SAF picker path removed
- Setup screen UI polish: smaller logo, thin outline borders on text fields
- Removed support section from About page (moved to Donate page)
- Qobuz squid.wtf region fallback for blocked regions
- Setup screen converted to PageView flow with animated progress bar and modern card layouts
- Tutorial screen aligned with Setup Screen design, updated typography and softened UI shapes
- Larger, more accessible navigation buttons for onboarding flow
- Reduced visual noise by removing unnecessary glow effects

### Fixed

- Android 10+ `permission denied` when writing to `/storage/emulated/0` (now handled via SAF)
- SAF history repair: auto-resolve missing content URIs using tree + filename
- SAF download fallback: retry in app-private storage when SAF write fails
- Tidal DASH manifest writing when output path is a file descriptor (no invalid `.m4a` path)
- External LRC output in SAF mode
- Restored old-device renderer fallback while using `FlutterFragmentActivity` by injecting shell args from a custom `FlutterFragment` (`--enable-impeller=false` on problematic devices)
- Preserved Flutter fragment creation behavior (cached engine, engine group, new engine) while adding Impeller fallback support
- SAF tree picker result now consistently returns `tree_uri` payload with persisted URI permission handling
- SAF share file now copies to temp before sharing (fixes share from SAF content URI)
- Home feed not updating after installing extension with homeFeed capability (no longer requires app restart)
- Library scan hero card showing 0 tracks during scan (now shows scanned file count in real-time)
- Library folder picker no longer requires MANAGE_EXTERNAL_STORAGE on Android 10+ (uses SAF tree picker)
- One-time SAF migration prompt for users updating from pre-SAF versions
- Fixed `fileModTime` propagation across Go/Android/Dart so incremental scan cache is stored and reused correctly
- Fixed SAF incremental scan key mismatch (`lastModified` vs `fileModTime`) and normalized result fields (`skippedCount`, `totalFiles`)
- Fixed incremental scan progress when all files are skipped (`scanned_files` now reaches total files)
- Removed duplicate `"removeExtension"` branch in Android method channel handler (eliminates Kotlin duplicate-branch warning)

---

## [3.4.2] - 2026-02-04

### Improved

- **Mobile Network Reliability**: All providers (Qobuz, Tidal, Amazon, Deezer) now have retry logic with exponential backoff
  - Increased API timeouts: 15s → 25s (Deezer, Qobuz, Tidal), 30s (Amazon)
  - Up to 3 retry attempts per API call (500ms → 1s → 2s backoff)
  - Retryable: timeout, connection reset/refused, EOF, HTTP 5xx, HTTP 429
- **SongLink ID Extraction**: Extract QobuzID/TidalID directly from SongLink URLs
  - New fields in `TrackAvailability`: `QobuzID`, `TidalID`
  - Qobuz/Tidal now use direct Track ID from SongLink instead of re-parsing URLs
- **Qobuz Download Flow**: New Strategy 3 - get QobuzID from SongLink before ISRC search
  - Cache hit now uses `GetTrackByID()` directly instead of searching again
  - Pre-warm cache tries SongLink first before direct ISRC search
- **Tidal Download Flow**: Use `availability.TidalID` directly from SongLink struct

---

## [3.4.1] - 2026-02-04

### Fixed

- Metadata Priority order now persists after app restart
- Download Provider Priority order now persists after app restart

---

## [3.4.0] - 2026-02-03

### Highlights

- **Local Library Scanning** ([#117](https://github.com/spotiflacapp/SpotiFLAC-Mobile/issues/117)): Scan existing music collection to detect duplicates (FLAC, M4A, MP3, Opus, OGG)
- **Duplicate Detection** ([#117](https://github.com/spotiflacapp/SpotiFLAC-Mobile/issues/117)): "In Library" badge on tracks matching by ISRC or track name + artist
- **Unified Library Tab**: History renamed to Library, shows Downloaded + Local Library tracks with source badges

### Added

- Local Album Screen with cover art, disc grouping, and selection mode
- Albums tab shows local library albums with folder icon badge
- Singles filter includes local library singles
- Advanced library filters: Source, Quality, Format, Date
- Cover art extraction from embedded tags (FLAC, MP3, Opus/Ogg)
- "Already in Library" notification when downloading existing tracks
- Spotify secrets now stored in secure storage (`flutter_secure_storage`)
- **Multi-Service Link Support**: Share links from Deezer, Tidal, and YouTube Music (in addition to Spotify)
  - Deezer: Full support for track, album, playlist, artist links
  - Tidal: Track links converted via SongLink to Spotify/Deezer for metadata
  - YouTube Music: Handled via ytmusic extension URL handler
- Local library tracks now open metadata screen on tap

### Changed

- Extension HTTP sandbox enforces HTTPS and blocks private IPs
- Extension file sandbox validates paths with boundary-safe checks

### Fixed

- Search filter bar now only appears after results load, not during loading
- MP3/Ogg metadata parsing (ID3v2 extended headers, Ogg packet reassembly)
- Library scan metadata (ISRC, disc number, release date)
- Cover cache robustness (size + mtime cache key)
- Local library selection and delete in list/grid views
- Albums/Singles count includes local library items

---

## [3.3.6] - 2026-02-02

### Added

- **WiFi-Only Download Mode**: Pause downloads on mobile data, auto-resume on WiFi (Settings > Download > Download Network)
- Added `connectivity_plus: ^6.0.3` dependency

---

## [3.3.5] - 2026-02-01

Same as 3.3.1 but fixes crash issues caused by FFmpeg.

### Added

- **Export Failed Downloads**: Export failed downloads to TXT file for easy lookup on other platforms
- **Auto-Export Setting**: Option to automatically export failed downloads when queue finishes

### Fixed

- **FFmpeg Crash**: Fixed crash issues during M4A to MP3/Opus conversion
- **Service Selection Ignored**: Fixed bug where selecting Qobuz/Amazon from service picker was ignored and always used Tidal instead
- **iOS iCloud Drive Permission Error**: Block iCloud Drive folder selection on iOS (Go backend cannot access iCloud due to sandboxing)

### Changed

- **Amazon Fallback Only**: Amazon Music is now grayed out in service picker and can only be used as fallback provider

---

## [3.3.1] - 2026-02-01

### Added

- **Clear All Queue Button**: Cancel all queued downloads with one tap ([#96](https://github.com/spotiflacapp/SpotiFLAC-Mobile/issues/96))
- **IDHS Fallback**: Fallback link resolver when SongLink fails (rate limited 8 req/min)
- **Lossy Bitrate Options**: MP3 (320/256/192/128kbps), Opus (128/96/64kbps)
- **Search Filters**: Filter results by type (Tracks, Artists, Albums, Playlists)
- **Album/Playlist Search**: Deezer search now includes albums and playlists
- **New Languages**: Turkish (Kaan, BedirhanGltkn), Japanese (Re\*Index.(ot_inc))
- **Optional All Files Access**: Android 13+ no longer requires full storage access; enable in Settings if needed
- **Improved VPN Compatibility**: Better HTTP/2 support for users behind VPN or restricted networks

### Changed

- **Amazon Download API**: Switched to AfkarXYZ API
- **Qobuz Download API**: Added Jumo API as fallback
- **Search Results**: Reduced artist limit from 5 to 2

### Fixed

- **MP3 Download Error 403**: Fixed 403 Forbidden error when downloading MP3 files ([#108](https://github.com/spotiflacapp/SpotiFLAC-Mobile/issues/108))
- **Opus Cover Art**: Implemented METADATA_BLOCK_PICTURE for proper cover embedding
- **Deezer Pagination**: Fixed >25 tracks only showing first 25 ([#112](https://github.com/spotiflacapp/SpotiFLAC-Mobile/issues/112))
- **Duplicate Embed Lyrics Setting**: Removed from Options page ([#110](https://github.com/spotiflacapp/SpotiFLAC-Mobile/issues/110))

---

## [3.2.1] - 2026-01-22

### Added

- **Artist/Album + Singles Folder Structure**: Singles go inside artist folder (`Artist/Album/`, `Artist/Singles/`)
- **Embed Lyrics Button**: Manually embed online lyrics into tracks from Track Info screen (preserves synced timestamps)
- **Pause/Resume Button**: Added pause and resume controls next to "Downloading" header in History screen
- **Instrumental Detection**: Tracks marked as instrumental on lrclib.net now show "Instrumental track" instead of "Lyrics not available"

### Fixed

- **Lyrics**: Multi-artist tracks now search by primary artist first, then full string
- **Lyrics**: Metadata tags (`[ti:...]`, `[ar:...]`, `[by:...]`) no longer shown in display
- **Lyrics**: Embed button now correctly appears for tracks with online lyrics
- **Lyrics**: Manual embed preserves original timestamps instead of plain text
- **iOS**: Fixed "File not found" after 3.1.x → 3.2.0 update (container UUID migration)
- **Home Feed**: Greeting now uses device local time
- **Deezer**: Track position fallback to index+1 when API returns 0
- **Localization**: Fixed 16 ICU plural syntax warnings in Spanish & Portuguese

### Performance

- **Home Feed**: Precomputed Quick Picks section flag and reduced per-page allocations; explore state now watched by field to cut rebuilds
- **Home Recent**: Cached recent-access aggregation and limited list allocations for recent downloads
- **Settings/Theme/Recent**: Cached SharedPreferences instance to avoid repeated `getInstance()` calls
- **History/DB**: Batched iOS path migration updates to reduce write overhead
- **Download Queue**: Reduced polling allocations and avoided double-load scheduling for history
- **Misc**: Precompiled regex in share intent, update dialog, extensions error parsing, log analysis, and LRC cleanup; faster palette cache hits and log filtering

---

## [3.2.0] - 2026-01-22

> **Note:** Starting from v3.2.0, changelogs will be concise.

### Highlights

- **Discography Download** (Highly Requested): Download entire artist discography with album selection mode
- **Home Feed / Explore**: Personalized sections from spotify-web and ytmusic extensions
- **SQLite History Database**: O(1) lookups, non-blocking writes

### Added

- Discography download with options: All, Albums Only, Singles Only, or Select Albums
- Artist navigation from album screen (tap artist name)
- Home feed sections with pull-to-refresh
- YT Music Quick Picks swipeable UI
- `gobackend.getLocalTime()` API for extensions
- Track duration in home feed items
- Release date badge in album info card

### Improved

- Album track list shows track number instead of cover image
- Download buttons with more rounded corners
- Downloaded songs in Recent show primary-colored subtitle

### Fixed

- Home feed timezone detection
- Track duration 0:00 when downloading from home feed

### Extensions

- spotify-web v1.8.1: Home feed, artist_id support
- ytmusic v1.6.1: Home feed, artist_id support

---

## [3.1.3] - 2026-01-19

### Added

- **External LRC Lyrics File Support**: Option to save lyrics as separate .lrc files for compatibility with external music players
  - New "Lyrics Mode" setting in Settings > Download > Lyrics section
  - Three modes available:
    - **Embed in file** (default): Lyrics stored inside FLAC metadata
    - **External .lrc file**: Save lyrics as separate .lrc file next to audio file
    - **Both**: Embed and save external .lrc file
  - Perfect for players like Samsung Music that prefer external .lrc files
  - LRC files include metadata headers (title, artist, by:SpotiFLAC-Mobile)
  - Works with all download services (Tidal, Qobuz, Amazon)
- **CSV Import Quality Selection**: Choose audio quality when importing CSV playlists
  - Quality picker now appears before adding CSV tracks to download queue
  - Select between FLAC qualities (Lossless, Hi-Res, Hi-Res Max) or MP3
  - Respects "Ask quality before download" setting - uses default quality if disabled
  - **Persistent Cover Image Cache**: Album/track cover images now cached to persistent storage instead of temporary directory
  - Cover images no longer disappear when app is closed or device restarts
  - Cache stored in `app_flutter/cover_cache/` directory (not cleared by system)
  - Maximum 1000 images cached for up to 365 days
  - Covers are cached when displayed in History, Home, Album, Artist, or any other screen
  - New `CoverCacheManager` service with `clearCache()` and `getStats()` methods for future cache management
- **Extended Metadata from Deezer Enrichment**: Track downloads now include label, copyright, and genre metadata from Deezer
  - New fields in `ExtTrackMetadata`: `label`, `copyright`, `genre`
  - Metadata fetched during `enrichTrack()` via Deezer album API
  - Embedded as FLAC Vorbis comments: `GENRE`, `ORGANIZATION` (label), `COPYRIGHT`
  - Works for both extension downloads and built-in provider downloads (Tidal, Qobuz, Amazon)
- **Track Metadata Screen Extended Info**: Genre, label, and copyright now displayed in track metadata screen
  - Added `genre`, `label`, `copyright` fields to `DownloadHistoryItem` model
  - Metadata is stored in download history and persists across app restarts
  - New localization strings: `trackGenre`, `trackLabel`, `trackCopyright`
- `**utils.randomUserAgent()` for Extensions\*\*: New utility function for extensions to get random browser User-Agent strings
  - Returns modern Chrome User-Agent format: `Chrome/{120-145}.0.{6000-7499}.{100-299}` with `Windows NT 10.0`
  - Useful for extensions that need to rotate User-Agents to avoid detection

### Fixed

- **Portuguese Language Bug**: Fixed locale parsing for languages with country codes (e.g., pt_PT, es_ES)
  - App now correctly loads Portuguese and Spanish translations
  - Updated Portuguese label to "Português (Brasil)"
- **VM Race Condition Panic**: Fixed `panic during execution: runtime error: index out of range [-2]` crash when switching search providers
  - Root cause: Goja VM was being accessed concurrently by multiple goroutines without synchronization
  - Added `VMMu sync.Mutex` to `LoadedExtension` struct
  - Added mutex lock/unlock to ALL `ExtensionProviderWrapper` methods:
    - `SearchTracks`, `GetTrack`, `GetAlbum`, `GetArtist`
    - `EnrichTrack`, `CheckAvailability`, `GetDownloadURL`, `Download`
    - `CustomSearch`, `HandleURL`, `MatchTrack`, `PostProcess`
  - Prevents race conditions when rapidly switching between extension search providers
- **Tidal Release Date Fallback**: Fixed missing release date in FLAC metadata when downloading from Tidal
  - Now uses Tidal API's release date when `req.ReleaseDate` is empty
  - Ensures release date is always embedded in downloaded files
- **Extended Metadata for M4A→FLAC Conversion**: Fixed genre, label, and copyright not being embedded when converting Amazon M4A to FLAC
  - Flutter now extracts extended metadata from Go backend response
  - Passes `genre`, `label`, `copyright` parameters to `_embedMetadataAndCover()`
  - Tags correctly embedded during FFmpeg conversion
- **Extended Metadata for MP3 Conversion**: Genre, label, and copyright now embedded in MP3 files when converting from FLAC
  - Added `genre`, `label`, `copyright` parameters to `_embedMetadataToMp3()`
  - Tags embedded as ID3v2: `GENRE`, `ORGANIZATION` (label), `COPYRIGHT`

### Extensions

- **spotify-web Extension**: Updated to v1.7.0
  - Added `getMetadataFromDeezer()` function to fetch extended metadata:
    - ISRC from track
    - Label from album
    - Copyright (generated as "YEAR LABEL")
    - Genre from album genres
    - Release date
  - `enrichTrack()` now returns all extended metadata to Go backend
  - Replaced all hardcoded User-Agent strings with `utils.randomUserAgent()`

### Performance

- **Faster App Startup**: Notification, Share Intent, and Cover Cache Manager initialization now run in parallel
- **Download Queue Polling**: Batched progress updates reduce rebuilds and list allocations during active downloads
- **Queue Item Updates**: Status/progress updates now skip no-op changes and update by index for fewer allocations
- **Directory Creation**: Download output folders are created once per path, reducing repeated I/O for albums/singles
- **Search Results Rendering**: Single-pass filtering avoids repeated `indexOf` calls for large result sets
- **Queue Lookups in UI**: O(1) lookup for queue status in Home/Album/Playlist/Artist track lists
- **History Filtering**: Album/single counts and grouping are computed once per build
- **Downloaded Album View**: Tracks are grouped by disc in one pass to reduce filtering overhead
- **Track Metadata Screen**:
  - Palette extraction deferred until after transition; reduced sample size for smoother navigation
  - File stat uses a single syscall and only triggers state updates on change
  - Static regex/month table avoids repeated allocations
  - Cover precached before opening metadata from history/queue/recents
- **Flutter Provider Optimizations**:
  - Cache `SharedPreferences` instance in `DownloadHistoryNotifier` and `DownloadQueueNotifier` to avoid repeated `getInstance()` calls
  - Precompile regex for folder name sanitization and year extraction (top-level `final`)
  - Use `indexWhere` instead of `firstWhere` with placeholder object to reduce allocations in queue processing
- **Flutter UI Optimizations**:
  - Selective `ref.watch()` for `downloadQueueProvider` (watch only `queuedCount` or `items` instead of entire state)
  - Pass `Track` directly to `_buildTrackTile()` instead of index lookup inside builder
  - Pass `historyItems` as parameter to `_buildRecentAccess()` to avoid `ref.read()` inside method
- **M4A Metadata Embedding**: Streaming implementation reduces memory usage for large files
  - Uses `os.Open()` + `ReadAt` instead of `os.ReadFile()` (no full file load into memory)
  - Atomic file replacement via temp file + rename for safer writes
  - New helper functions: `findAtomInRange()`, `readAtomHeaderAt()`, `copyRange()`

### Backend

- **Deezer ISRC Fetching**: Uses ISRCs already present in payloads and caches them, cutting extra API calls
- **SearchAll Allocation**: Preallocated slices to reduce allocations during Deezer search
- **HTTP Client Helper**: Refactored HTTP client creation to use `NewHTTPClientWithTimeout()` helper function across `lyrics.go`, `qobuz.go`, `tidal.go`

### Technical

- **Go Backend Changes**:
  - `go_backend/extension_providers.go`: Added `Label`, `Copyright`, `Genre` fields to `ExtTrackMetadata`; added mutex locks to all provider methods
  - `go_backend/extension_manager.go`: Added `VMMu sync.Mutex` to `LoadedExtension` struct
  - `go_backend/extension_runtime.go`: Added `utils.randomUserAgent` function
  - `go_backend/extension_runtime_utils.go`: Added `randomUserAgent()` implementation
  - `go_backend/httputil.go`: Updated `getRandomUserAgent()` to use modern Chrome versions
  - `go_backend/tidal.go`: Added release date fallback logic
  - `go_backend/exports.go`: Added `Genre`, `Label`, `Copyright` fields to `DownloadResponse`
- **Flutter Changes**:
  - `lib/services/cover_cache_manager.dart`: New persistent cache manager for cover images (365 days, 1000 images max)
  - `lib/widgets/cached_cover_image.dart`: Wrapper widget for CachedNetworkImage with persistent cache
  - `lib/main.dart`: Added `CoverCacheManager.initialize()` to app startup
  - `lib/screens/*.dart`: All 11 screens updated to use persistent cache manager for CachedNetworkImage
  - `lib/providers/download_queue_provider.dart`: Updated `_embedMetadataAndCover()` to accept and embed genre, label, copyright; added `genre`, `label`, `copyright` fields to `DownloadHistoryItem`
  - `lib/screens/track_metadata_screen.dart`: Display genre, label, copyright in metadata grid
  - `lib/l10n/arb/app_en.arb`: Added `trackGenre`, `trackLabel`, `trackCopyright` localization strings

### Dependencies

- Added `flutter_cache_manager: ^3.4.1` (explicit dependency for persistent cache)
- Added `path: ^1.9.0` (for cache directory path handling)

---

## [3.1.2] - 2026-01-19

### Added

- **New Languages**: Added Spanish (es) and Portuguese (pt) translations
  - Spanish: Credits 125 ([@credits125](https://crowdin.com/profile/credits125))
  - Portuguese: Pedro Marcondes ([@justapedro](https://crowdin.com/profile/justapedro))
  - Russian: Владислав ([@odinokiy_kot](https://crowdin.com/profile/odinokiy_kot))
- **Quick Search Provider Switcher** ([#76](https://github.com/spotiflacapp/SpotiFLAC-Mobile/issues/76)): Dropdown menu in search bar for instant provider switching
  - Tap the search icon to reveal a dropdown menu with all available search providers
  - Shows default provider (Deezer based on metadata source setting) at the top
  - Lists all enabled extensions with custom search capability
  - Displays extension icons when available
  - Checkmark indicates currently selected provider
  - Search hint text updates immediately when switching providers
  - Re-triggers search automatically if there's existing text in the search bar
  - Eliminates need to navigate to Settings > Extensions > Search Provider
- **Extension Button Setting Type** ([#74](https://github.com/spotiflacapp/SpotiFLAC-Mobile/issues/74)): New setting type for extension actions
  - Extensions can define `button` type in manifest settings
  - Triggers JavaScript function when tapped (e.g., start OAuth flow)
  - Useful for authentication, manual sync, or any custom action
- **Genre & Label Metadata** ([#75](https://github.com/spotiflacapp/SpotiFLAC-Mobile/issues/75)): Downloaded tracks now include genre and record label information
  - Fetches genre and label from Deezer album API for each track
  - Embeds GENRE, ORGANIZATION (label), and COPYRIGHT tags into FLAC files
  - Works automatically when Deezer track ID is available (via ISRC matching)
  - Supports all download services (Tidal, Qobuz, Amazon) and extension downloads
- **MP3 Quality Option** ([#69](https://github.com/spotiflacapp/SpotiFLAC-Mobile/issues/69)): Optional MP3 download format with FLAC-to-MP3 conversion
  - New "Enable MP3 Option" toggle in Settings > Download > Audio Quality
  - When enabled, MP3 (320kbps) appears as a quality option alongside FLAC options
  - Available in both the quality picker dialog and default quality settings
  - Works with all services (Tidal, Qobuz, Amazon) and extensions
- **MP3 Metadata Embedding**: Full metadata support for MP3 files
  - Cover art embedded using ID3v2 tags
  - Synced lyrics embedded (fetched from lrclib.net)
  - All metadata preserved: title, artist, album, album artist, track/disc number, date, ISRC
  - Automatic tag conversion from Vorbis comments (FLAC) to ID3v2 (MP3)
- **Dominant Color Header**: Album, Playlist, Downloaded Album, and Track Metadata screens now feature dynamic header backgrounds
  - Extracts dominant color from cover art using `palette_generator`
  - Creates a gradient from dominant color to theme surface color
  - Smooth 500ms color transition animation
- **Larger Cover Art**: Cover images on detail screens are now 50% of screen width (previously 140px fixed)
  - More prominent album artwork display
  - Larger shadow and rounded corners (20px radius)
  - Higher resolution cover caching
- **Sticky Title**: Title appears in AppBar when scrolling past the info card
  - Smooth fade-in animation (200ms) when scrolling down
  - Title hidden when header is expanded (shows in info card instead)
  - AppBar uses theme color (surface) for clean, native look
  - Works on Album, Playlist, Downloaded Album, Track Metadata, and Artist screens
- **Artist Name in Album Screen**: Album info card now displays artist name below album title
  - Extracted from first track's artist metadata
  - Styled with `onSurfaceVariant` color for visual hierarchy
- **Disc Separation for Multi-Disc Albums** ([#70](https://github.com/spotiflacapp/SpotiFLAC-Mobile/issues/70)): Downloaded albums with multiple discs now display tracks grouped by disc
  - Visual disc separator header showing "Disc 1", "Disc 2", etc.
  - Tracks sorted by disc number first, then by track number
  - Single-disc albums display normally without separators
  - Fixes confusion when albums have duplicate track numbers across discs
- **Album Grouping in Recents** ([#70](https://github.com/spotiflacapp/SpotiFLAC-Mobile/issues/70)): Downloads now show as albums instead of individual tracks in the Recent section
  - Prevents flooding the recents list when downloading full albums
  - Groups tracks by album name and artist
  - Tapping navigates directly to the downloaded album screen
  - Shows the most recent download time for each album

### Changed

- **FFmpeg FLAC-to-MP3 Conversion**: Improved conversion process
  - MP3 files now saved in the same folder as FLAC (no separate MP3 subfolder)
  - Original FLAC file automatically deleted after successful conversion
  - New `embedMetadataToMp3()` method for MP3-specific tag embedding
- **Sticky Header Theme Integration**: AppBar background uses `colorScheme.surface` instead of dominant color when collapsed
  - Dark theme: Black background with white text
  - Light theme: White background with black text
  - Matches modern app behavior for better readability

### Fixed

- **MP3 Quality Display in Track Metadata**: Fixed incorrect quality display for MP3 files
  - MP3 files now show "320kbps" instead of FLAC's bit depth/sample rate
  - History no longer stores FLAC audio specs for converted MP3 files
  - Both File Info badges and metadata grid show correct MP3 quality
- **Empty Catch Blocks**: Fixed analyzer warnings for empty catch blocks
  - `download_queue_provider.dart`: Added comments explaining why polling errors are silently ignored
  - `track_provider.dart`: Added comments explaining why availability check errors are silently ignored
  - `ffmpeg_service.dart`: Added proper error logging for temp file cleanup failures
- **Russian Plural Forms**: Fixed ICU syntax warnings in Russian localization
  - Removed redundant `=1` clauses that were overriding `one` plural category
  - Affected 10 plural strings including track counts and delete confirmations
  - Plurals now correctly handle Russian grammar (1 трек, 2 трека, 5 треков)

### Dependencies

- Added `palette_generator: ^0.3.3+4` for cover art color extraction

---

## [3.1.1] - 2026-01-17

### Added

- **Lyrics Caching**: Lyrics are now cached for 24 hours to reduce API calls and improve performance
  - Thread-safe cache with automatic expiration
  - Cache key based on artist, track, and duration
  - Log indicator shows "(cached)" when lyrics are served from cache
- **Lyrics Duration Matching**: Improved lyrics accuracy with duration-based matching
  - Compares track duration with lrclib.net results
  - 10-second tolerance to handle version differences (radio edit, remaster, etc.)
  - Prioritizes synced lyrics over plain text when duration matches
  - Falls back gracefully if no duration match found
- **Deezer Cover Art Upgrade**: Cover art from Deezer CDN now automatically upgraded to maximum quality
  - Detects Deezer CDN URLs (`cdn-images.dzcdn.net`)
  - Upgrades cover resolution to 1800x1800 (max available)
  - Works alongside existing cover upgrade
- **Live Search for Extensions**: Search-as-you-type functionality for extension search
  - 800ms debounce delay to prevent excessive API calls
  - Minimum 3 characters required before searching
  - Concurrency control to prevent race conditions in extension runtime
  - Queues pending searches if a search is already in progress
- **Russian Language Support**: Added Russian (Русский) translation - 99% complete
  - Translated via Crowdin community contributions
  - Covers all UI elements, settings, and error messages

### Fixed

- **ISRC Index Race Condition**: Fixed repeated index rebuilding during parallel downloads
  - Added per-directory build lock using `sync.Map` and `sync.Mutex`
  - Double-check locking pattern ensures index is built only once
  - Significantly improves performance during CSV import with many tracks
- **Queue Tab Scroll Exception**: Fixed Flutter rendering exception with NestedScrollView
  - Disabled Material 3 stretch overscroll indicator that caused `_StretchController` assertion
  - Wrapped NestedScrollView with ScrollConfiguration to prevent `setState during build` errors
  - Issue was especially noticeable during rapid queue updates (CSV import)
- **CSV Import**: Fixed CSV export not being parsed correctly
  - Added support for `Artist Name(s)` header (with parentheses)
  - Added support for `Track URI` header for track IDs
  - Added `artists` and `track_id` as alternative header names
  - Now correctly parses "Liked Songs" and playlist exports

---

## [3.1.0] - 2026-01-16

### Added

- **Recent Access History**: Quick access to recently visited content when tapping the search bar
- **Artist Screen Redesign**: Full-width header, monthly listeners, top tracks section
- **Extension Store Update Badge**: Badge indicator showing available extension updates
- **Extension Compatibility Warning**: Warning for extensions requiring newer app version
- **Year in Album Folder Name**: New folder structure options with release year
- **Extension Album/Playlist/Artist Support**: Extensions can now return collections in search
- **Odesli Integration**: YouTube Music extension can now match tracks to Deezer/Tidal/Qobuz
- **Download Cancel**: Properly stops in-flight downloads

### Changed

- Search bar behavior improved with recent access history

### Fixed

- Multiple extension-related fixes for artist, album, and playlist handling
- UI fixes for search, settings, and navigation

---

## [3.0.0] - 2026-01-14

### Extension System (Major Feature)

SpotiFLAC 3.0 introduces a powerful extension system that allows third-party integrations for metadata, downloads, and more.

- **Extension Store**: Browse and install extensions directly from the app
- **Web Extension**: Metadata provider for personalized playlists
- **Extension Capabilities**: Custom search, URL handlers, thumbnail ratios, post-processing
- **Extension APIs**: Full HTTP, storage, file, and crypto support
- **Security**: Sandboxed JavaScript runtime with permission-based access

### Added

- Album folder structure settings
- Separate singles folder option
- Year in album folder name
- Parallel API calls for faster downloads
- Swipeable history filters

### Fixed

- Tab edge overscroll
- Extension duplicate load error
- Settings item highlight on swipe
- Back gesture freeze on Android 13+
- Bottom overflow in dialogs
- Japanese artist name matching
- Multi-artist matching
- Max resolution cover download
- Various extension-related fixes

---

_For older versions, see [GitHub Releases_](https://github.com/spotiflacapp/SpotiFLAC-Mobile/releases)

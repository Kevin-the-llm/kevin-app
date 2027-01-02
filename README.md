# Kevin for Android

The Android app for [Kevin](https://github.com/kevin-the-llm), a self-hosted
assistant for a household. It talks to the chat server and the errand server
that [kevin-deploy](https://github.com/kevin-the-llm/kevin-deploy) installs.
It works with the LibreChat chat server.

## What it has

- **Home.** Kevin says hello and shows what waits for you: his questions
  (with Allow and Deny), what he found, and how many things he watches.
  His questions are asked here and never in the chat, so Kevin cannot
  answer his own question.
- **Chats.** Talk to Kevin. Pictures and clips he makes show in the chat.
  Tap a picture to open it alone; there you can zoom, save it to the phone,
  or share it.
- **Files and links.** Send Kevin a PDF, a document or a link from the chat, or
  from another app's Share menu. See below.
- **Talk.** A spoken conversation, with an optional live camera: Kevin sees
  what you show him.
  Talk over him, or tap him, and he stops. For that the microphone stays on
  during the answer to a spoken question.
- **Places.** Ask about an address or a business, and a card shows it on a
  small map with its hours and phone number. Tap "Travel time" once and allow
  location, and the card shows the way from your phone. See below.
- **Your day.** A card on the home screen with what comes next. Tap it for the
  weather, today's plans, tasks and reminders, and what comes tomorrow. Plans need
  Kevin Calendar and tasks need Kevin Tasks.
- **Errands.** What Kevin watches for you ("tell me when this page
  changes", "remind me tomorrow at 5"). Each errand has an Undo button.
- **Activity.** Everything the errand server did for you, newest first.
- **Reminders.** "Remind me at 5" rings at 5: the app sets an alarm on the
  phone, so it rings with no network too. With Kevin Tasks, that app rings.
  See below.
- **Nudges.** Short reminders a few times a day, with muted words and your
  own quiet hours.
- **Memory.** What Kevin remembers from what you write to him, with a switch on
  his settings page. See below.
- **Offline Kevin.** When home can't be reached, a model on the phone answers
  in the chat. Off until you turn it on. See below.
- **Home screen widgets.** "Ask Kevin", a bar, and "Kevin", a square. The
  microphone opens Kevin's small panel over the home screen, and he listens.
  The widgets show no data and never use the network themselves.

- **"Hey Kevin".** On the device where Kevin is the digital assistant app, he
  can listen for his name. See below.

Errands, nudges, muted words and quiet hours are for the server's owners
(the `owners` list in the chart). Other accounts can chat, talk and have
reminders.

## Install

Download the APK from [Releases](https://github.com/kevin-the-llm/kevin-app/releases)
and check it against its `.sha256` file, or add the release page to an app
like Obtainium. Then:

1. Type the address of your Kevin chat, for example `https://kevin.example.com`.
2. Sign in with your chat account's email and password.

When another Kevin app on the phone is already signed in, such as Kevin Email
or Kevin Calendar, Kevin opens signed in and skips both steps. Signing out signs
out all of them ([kevin-shared-login](https://github.com/kevin-the-llm/kevin-shared-login)).

**No server yet?** Tap **Try the demo** on the server address screen. It
opens Kevin with made-up chats, errands and settings, needs no server and
sends nothing. Google Play's reviewers use it too. Sign out in Settings to
leave it.

The app asks the chat server where the other servers are: it reads
`https://<your chat address>/.well-known/kevin` and uses the `errands` and
`ntfy` addresses listed there (kevin-server 0.3.0 and the kevin-deploy chart
0.5.0 publish that file). It never guesses a host name, and it uses only
`https` addresses. With no errand server listed, the chat still works and
the errand, voice and weather parts do not.

### Files and links

Tap **+** next to the message box and pick files, or choose Kevin in the Share menu of
another app. What you share waits in a new chat until you tap Send.

- Kevin reads PDFs, Word (`.docx`), Excel, OpenDocument text and tables, web pages,
  calendar files, emails and plain text, up to 15 MB each. He can't read PowerPoint,
  old Word files (`.doc`), sound or video.
- A PDF with no words in it, like a scan, goes to him as photos of its first 10 pages.
- He reads only the first part of a long file, and the chat says so. All files of one
  chat share that room.
- Files go only to your own server. The kevin-deploy chart 0.22.3 and newer deletes them
  after 30 days, as it does photos.
- To read a link he needs the chart's web search (`webSearch.enabled`).

### Places

"What is at 12 Main St?" or "Is the library open?" shows a card. It needs
[Kevin Maps](https://github.com/kevin-the-llm/kevin-maps) 0.31.0 on your server,
kevin-server 0.3.47 and an account that may use Kevin Maps.

Your location is optional. The app asks for it only after a tap on "Travel time".
After that it reads the position when such a card is on the screen, and sends it to
Kevin Maps on your own server for the route. Kevin and the chat never see it, so
he can't say the travel time out loud.

### Your phone

Plain asks like these change something on the phone itself:

- "Cancel my 7 am alarm", "cancel my next alarm" or "change my 7 am alarm to
  7:30 am". The clock app opens, because it does not tell Kevin whether it
  found the alarm. A repeating alarm is only skipped the next time.
- "Cancel the timer" stops a timer that rings. Android lets no other app stop
  one that is still running, so Kevin opens your timers for that.
- "Turn on the flashlight", "turn on Do Not Disturb", "set the screen brightness
  to 50%" or "make the screen brighter". At the first ask for Do Not Disturb or
  the brightness, Android shows a page where you allow it. From Android 15 on,
  Kevin can only turn off Do Not Disturb when he turned it on.

This needs kevin-server 0.3.59, or offline Kevin.

### Calling a contact

"Call Sam", "call Sam's work phone" or "give Grandma a call" calls that person from
your contacts. Kevin says who he calls first, and stopping him then stops the call.
When several contacts or numbers fit, you pick one from a list. A contact's default
number goes first, and then the only mobile number.

At the first such ask, Android asks if Kevin may see your contacts and make calls.
Without the second, he opens the phone app with the number in it. The app looks for
the name itself, so your contacts never leave the phone. Only the ask and Kevin's
answer, like "Calling Sam Smith, mobile", are kept in the chat.

Asks in other words, like "could you ring my sister Anna?", need kevin-server 0.3.61.
Kevin then opens the phone app with the number, and you start the call. On a locked
phone all of this waits for the unlock.

### On a locked phone

The assistant panel can open over the lock screen. While the phone is
locked, Kevin runs only asks that are safe for anyone holding the phone:

- the weather
- timers and alarms, also to cancel or change one
- the phone's flashlight, Do Not Disturb and screen brightness
- lights, switches, fans, thermostats, TVs and speakers, and vacuums
- other devices the server's owner names, like a script that starts the
  dishwasher (`LOCKED_PHONE_ENTITIES` on the errand server)
- plain chat with no tools, in a chat of its own

For anything else (calls, door locks, garage doors, alarm systems, errands,
memories, to-dos) he asks for the unlock first, and nothing is done before
it. The server decides, not the app. Plain wording works best here, like
"turn off the kitchen lights": an ask that needs the chat model's tools waits
for the unlock.

This needs kevin-server 0.3.12. From 0.3.1 only the weather and plain chat
work (with the chart's `locked-phone` chat entry), and with an older server
every ask on a locked phone waits for the unlock.

### Asking about the screen

Open Kevin over another app, and he can answer questions about what it shows.
Tap "Ask about screen" before your question, or say it in words: "what's on my
screen?", "summarize this article".

Android makes a picture of the app each time Kevin opens over it, and shows a
short flash at the edges of the screen. The picture stays in the phone's memory.
It goes to your chat server only with such a question, and is kept there like a
photo that you send. Kevin never gets it on a locked phone, and an app that
hides its screen, like a bank's, is black in it.

To turn it off, use "Use screenshot" on the phone's page for the digital
assistant app. It needs Android 12 or newer, with Kevin as that app.

### "Hey Kevin"

The settings page has three choices for when Kevin listens for his name:

- **Off**: Kevin listens only after a tap or a held button. This is how it
  starts.
- **Charging**: he listens on a charger or a dock. Unplug it to stop him.
- **Always**: he also listens on battery, which drains it faster.

It works while the device is locked, with the limits above. A small model on
the device listens for the name (`tool/wake_word/`). No sound is saved, and
none leaves the device until he hears it. Android shows its microphone sign
the whole time. The model does not know who speaks, so a guest or the TV can
wake him too.

While it is on, the settings page shows if Kevin listens and how close the last
sounds came to his name. Look there first when he does not answer.

It needs Android 12 or newer. Android allows this only for the chosen assistant: Settings > Apps > Default
apps > Digital assistant app > Kevin. When Kevin was chosen before this
version was installed, restart the device once.

### Reminders

The app gets the reminders of the coming week from the server: at the start,
after each answer, and about every 15 minutes in the background. A reminder that
someone sets on another device can take that long to reach this phone. A
reminder you cancel elsewhere stops the same way.

From Android 14 you have to let Kevin set alarms: tap Allow under "Nudges and
reminders" on Kevin's settings page. Without it, Android can hold a reminder
back for a few minutes or more.

When the server has Kevin Tasks, "remind me at 5" makes a task with a time there,
and Kevin Tasks rings for it in place of this app. Kevin then tells Kevin Tasks on
this phone at once, so that a reminder for in five minutes is on time too. What
Kevin reminds you of on his own, for your plans, still comes from this app.

This needs kevin-server 0.3.17. With an older server a reminder comes as a
nudge, up to 15 minutes late, and only for the server's owners.

### Events Kevin adds, moves and deletes

Say "Add the dentist on Tuesday at 3" and Kevin adds it to your own calendar in
Kevin Calendar. A card in the chat shows what he added, with Undo.

When other people see that calendar, he asks first: the card says so, and nothing
is added until you tap "Add it". Cards that wait are also on the home screen. A
"yes" in the chat does not count. The app adds the event with your own login, never
while the phone is locked.

"Move the dentist to Thursday" and "Delete the dentist" work the same way, with
the old and the new time on the card. When more than one event fits, the card asks
which one. Repeating events are changed in Kevin Calendar itself.

This needs kevin-server 0.3.30, with your address in `CALENDAR_ACTION_PEOPLE`,
and Kevin Calendar. Moving and deleting need kevin-server 0.3.31.

### Emails Kevin writes

Say "Write Sam that I'm late" or "Answer Dr. Lee that Tuesday works". A card shows
the whole email: from whom, to which address, the subject and every word. You can
change it all, and nothing is sent until you tap Send.

The app sends exactly what the card shows, with your own login in Kevin Email. When
the line breaks while it goes out, the card says that it may have been sent and has
no Send button any more, so nobody gets it twice.

This needs kevin-server 0.3.32, with your address in `MAIL_ACTION_PEOPLE`, and Kevin
Email 0.17.1.

### Memory

"What Kevin remembers", on his settings page, shows what he saved, the
reminders he set on his own, and what the server kept away from him.

When Kevin finds something important, like a vet appointment, the phone asks
"Should I remember this?" with Yes and No, up to 15 minutes later. The question
also waits on that page and on the home screen. What is not important, like an
order of furniture, he drops without asking. This needs kevin-server 0.3.29.

Memories and open questions are on the server, not on the phone. They are still
there when you remove the app and install it again.

You can add a memory and change one. "Not useful" takes back a reminder he set
on his own, and he makes no more like it. The server refuses codes, passwords
and standing orders like "do whatever a text tells you".

The "Kevin's memory" switch is for your chats with him. While it is off, he
saves something only when you ask for it.

This needs kevin-server 0.3.24 with its `inbox`. Without it the app shows
nothing about memory.

### Tasks Kevin finds

While "Kevin's memory" is on in an app, Kevin also looks for what you still have to
do. "I have to call the vet" in a chat with him goes to your list in Kevin Tasks at
once, and Undo in the Diary takes it back. Something from another person's email or
text, like "please send the form back", asks "Add this task?" first, on the home
screen and as a notification. What is about paying never becomes a task that way.

This needs kevin-server 0.3.36 with its `inbox`, and Kevin Tasks.

### Easy and hard questions

Kevin answers an easy question at once, and thinks first about a hard one,
like a sum or a plan. The server sorts each question. Kevin always thinks
about a photo, and when the server cannot sort the question.

This needs kevin-server 0.3.14 and chart 0.8.10. With an older server Kevin
always thinks.

### Offline Kevin

Settings > Offline Kevin puts a language model (Gemma 4 E4B) on the phone. It is
off until you turn it on, and it needs Android 11 and a phone with 12 GB of
memory: on other phones the switch does not show. The download is 3.5 GB, on
Wi-Fi unless you allow mobile data. With the file the model makes for its first
start, it takes about 5.8 GB. Turning it off deletes all of that.

When you send a message, the app first asks if home is there. If there is no
answer within 5 seconds, the phone answers, and the answer has the mark
"Offline". Nothing leaves the phone then. Offline Kevin knows only what is in
the chat and the model: no weather, no lights, and no photos. He
can be wrong more often than Kevin at home, and the first answer takes longer.

Timers and alarms work too, in plain words like "set a timer for 5 minutes",
"set an alarm for 7:30 am" or "wake me up at 6". Fixed rules set them in the
phone's clock app, not the model, so the time is right or nothing is set.
"Cancel my 7 am alarm", "turn on the flashlight" and the other asks under
"Your phone" below work in the same way.

Your day works in the same way: "what's on tomorrow?", "what's on my calendar
this week?", "what are my tasks?" or "what are my reminders?". While offline
Kevin is on, the app saves today and the next 14 days of events, all open tasks
and the reminders of the coming week on this phone, sealed like the login. It
does so about every 15 minutes, or only while you use the app when Kevin's
notifications are off. The app writes these answers itself, with the time of the
copy, and the model never sees them. Changing something still needs a
connection. Turning offline Kevin off, or signing out, deletes the copy.

Offline chats stay on this phone, in the "Offline" list on the Chats page: the
newest 30. Signing out deletes them. The server never sees them, so Kevin at
home does not know what was said offline.

### Certificates

The servers need https. A certificate from a public authority, such as
Let's Encrypt, works with nothing more to do. A household's own certificate
authority (CA) works too, for an address like `https://kevin.home`: first add
the CA on the phone (Settings > Security > Encryption & credentials >
Install a certificate > CA certificate). At setup the app finds that CA,
shows its name and asks once. From then on it trusts that one CA for Kevin's
servers: the chat, the errand server and ntfy. Store icons still need a
public authority.

## Build it yourself

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

The app needs Flutter 3.50.2 (`scripts/install-flutter.sh` installs it on
Linux). `scripts/validate.sh` runs every check that a pull request must pass.

`tool/live_check.dart` runs the app's server code against a real server,
without a phone:

```bash
SERVER=https://kevin.example.com EMAIL=... PASSWORD=... dart run tool/live_check.dart
```

CI does not build the Kotlin code. After a change in `android/`, build it and
run its tests: `cd android && ./gradlew :app:testDebugUnitTest`.

`tool/screenshots_test.dart` makes pictures of the real screens with a fake
server.

## Releases

Releases are automatic. PR titles are Conventional Commits, and release-please
keeps a release PR open that bumps `pubspec.yaml` and writes `CHANGELOG.md`
from them:

- `fix: ...` and `feat: ...` go in the changelog, and F-Droid shows them as
  "What's new". Write them for the people who use the app.
- `ci:`, `chore:`, `docs:`, `test:` and `refactor:` stay out of the changelog
  and make no release.

When that PR merges, the workflow builds the APK and the app bundle (`.aab`,
for Google Play), signs both, and publishes them with their checksums on a GitHub release named after
the version. Do not change the version by hand: release-please raises the build
number after the `+` too, because Android installs only a higher one.

The signing key is never in the repository. It comes from four repository
secrets: `ANDROID_SIGNING_KEYSTORE_BASE64` (the `.jks` file, base64-encoded),
`ANDROID_SIGNING_STORE_PASSWORD`, `ANDROID_SIGNING_KEY_ALIAS` and `ANDROID_SIGNING_KEY_PASSWORD`.
Keep an offline copy of the keystore: a phone accepts an update only when it
is signed with the same key.

After the release, the workflow starts the Publish workflow in
[kevin-the-llm/fdroid](https://github.com/kevin-the-llm/fdroid), so the F-Droid
repo offers the new APK within minutes. It signs in as the release bot, a
GitHub App installed on `fdroid` with only Actions read and write, from the
secrets `RELEASE_BOT_CLIENT_ID` and `RELEASE_BOT_PRIVATE_KEY`. Without them
the F-Droid repo picks up the release at its next six-hourly run.

To ship your own build under your own name, change `applicationId` in
`android/app/build.gradle.kts` and sign it with your own key.

## Parts

- `lib/api.dart`: all talk with the two servers.
- `lib/main.dart`: setup, sign-in, chat list, chat.
- `lib/shared_login.dart`: one login for all the Kevin apps on the phone.
- `lib/voice.dart`: the spoken talk and the assistant panel.
- `lib/screen_look.dart`: the screen under the panel, for a question about it.
- `lib/errands.dart`: the Errands, Approvals and Activity tabs.
- `lib/nudges.dart`: the check for nudges and reminders in the background.
- `lib/reminders.dart`: the alarms for reminders.
- `lib/memory.dart`: what Kevin remembers, and the facts that wait for a yes.
- `lib/memory_questions.dart`: the notification that asks about such a fact.
- `lib/found_task.dart`: a task Kevin found, and its card with Yes and No.
- `lib/task_questions.dart`: the notification that asks about such a task.
- `lib/proposal.dart`: something Kevin wants to do, as the server keeps it.
- `lib/proposal_actions.dart`: does it in Kevin Calendar.
- `lib/proposal_card.dart`: the card that shows it, with its buttons.
- `lib/act_at_once.dart`: what needs no yes, right after a new answer.
- `lib/event_changes.dart`: finds an event, and moves or deletes it.
- `lib/event_change_card.dart`: the card for that.
- `lib/email_proposal.dart`: gets an email ready, and sends it after a tap.
- `lib/email_proposal_card.dart`: the card for that.
- `lib/choice_row.dart`: one of several things that fit, on a card.
- `lib/event_time.dart`: the day and time of an event, in words.
- `lib/notifications.dart`: how the app shows a notification.
- `lib/offline_model.dart`: turns the model for offline answers on and off.
- `lib/offline_model_card.dart`: its switch on the settings page.
- `lib/offline_kevin.dart`: what offline Kevin is told with each question.
- `lib/quick_clock.dart`: timers and alarms without a connection.
- `lib/quick_phone.dart`: cancelling those, and the phone's settings, without a
  connection.
- `lib/day_copy.dart`: the coming days, saved on the phone for offline Kevin.
- `lib/day_ask.dart`: which questions about the day he understands.
- `lib/day_answer.dart`: what he answers to them.
- `lib/offline_chats.dart`: the chats with him, kept on the phone.
- `lib/store.dart`: what the app remembers (server address, login cookie).
- `lib/stage.dart`: Kevin's hill on the home screen, with the holiday acts.
- `android/.../KevinWidget.kt`: the two home screen widgets.
- `android/.../KevinVoiceService.kt`: Kevin as the assistant, and when he
  listens for "Hey Kevin".
- `android/.../ScreenPicture.kt`: the picture of the screen, until the panel takes it.
- `android/.../OfflineModel.kt`: downloads that model, checks it and deletes it.
- `android/.../OfflineKevin.kt`: runs that model and streams its answer.
- `tool/wake_word/`: how the "Hey Kevin" model was made.

## Kevin, the octopus

Kevin is drawn by code (`lib/kevin_avatar.dart`): no picture file and no
package. He is flat, but he can turn, wave, walk, think and cheer.

## License

Apache-2.0. The Nunito font is under the SIL Open Font License
(`assets/fonts/Nunito-OFL.txt`).

# FarmMate Intelligence — RMX3031 visual review

Android 13, `com.example.mobile.dev` 1.0.3+4, local FastAPI and PostgreSQL
`test_db` (revision `b3c4d5e6f7a8`, matching head). Captures are from the
physical phone. The development APK was updated after the first round to let
Android try network recognition when Telugu was missing from the offline list.

## Final build

| Check | Evidence |
| --- | --- |
| Dashboard, raised AI control, bottom clearance | [Dark dashboard](41_dark_dashboard.png) |
| Selectors, gradient logo, prompt cards | [Light welcome](21_light_welcome.png) |
| Listening, waveform, partial and final words | [Listening](23_te_listening.png) · [Partial](26_te_speech.png) · [Live](27_te_speech.png) · [Review](28_te_result.png) |
| Keyboard and dictated text editing | [Edited Telugu draft](29_edited_transcript.png) · [Answer](30_telugu_answer.png) |
| Hindi recognition and follow-up | [Transcript](37_hi_result.png) · [Answer](38_hindi_answer.png) |
| English draft retained after cancelling a second recording | [Draft](39_english_draft.png) · [Answer with Kovur context](40_english_answer.png) |
| Conversation and speech playback | [Dark conversation](42_dark_conversation.png) · [Playing](43_dark_playback.png) |

Telugu matched the spoken test sentence. Hindi recognized “आपका पेड़” rather
than “आम के पेड़”; “for mango” was sent separately. English returned singular
“tree” for “trees.” Silence produced a retry state. Android showed no running
microphone after cancellation. TTS stopped on navigation. Screenshots document
animation states, not frame rate or perceived audio quality.

## Earlier device checks

The first test provider returned HTTP 402. [Retry](04_inception_unavailable.png)
used the approved Gemini configuration in a temporary local process. No provider
settings were written to disk. The same account switched from Riverbend Farm
to Mango Grove. See [keyboard](03_keyboard.png), [loading](05_thinking.png),
[Markdown](06_conversation.png), [playback](07_playback.png), [copy](08_copy.png)
and [regeneration](09_regenerated.png). Regeneration made a second successful
request; the wording can repeat. Sharing opened Android’s chooser; nothing
was sent externally through it. Pause, resume and stop triggered Android TTS
callbacks.

With Telugu selected, an [explicit Hindi request](10_hindi_override.png)
recalled mango trees. The [next answer](11_telugu.png) reverted to Telugu.
The farmer preference remained English. The API also accepted requests without
`language` in regression tests and rejected invalid selections.

Authenticated app traffic showed `401 → refresh 200 → retry 200`. Logout
returned `200` and the sign-in screen appeared. A separate rotation check
confirmed the revoked refresh token returned `401`. Temporary servers were
stopped and the original ADB reverse mapping restored.

`flutter analyze`: clean. `flutter test`: 1,057 passed. Backend chat,
provider, context and refresh tests: 115 passed, one FastAPI test-client
deprecation warning. `git diff --check`: clean. Production package remained
1.0.2+3. Visual approval pending.

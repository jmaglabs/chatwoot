# WhatsApp service window

How this fork decides whether a free message can go out on WhatsApp, and how to keep it right when Meta changes a rule.

## Two windows that are not the same thing

| | Service window (CSW) | Free Entry Point window (FEP) |
| --- | --- | --- |
| What it controls | If a free message can be sent | Only what Meta charges |
| Starts with | A message or a call of the customer, or the customer answering our call | Our answer, inside the service window, to a message that came from an ad |
| Lasts | 24 hours from the last event | 72 hours, or the expiry that Meta sends |
| When it ends | Only approved templates | The usual price comes back |

A Free Entry Point never allows a free message: with the service window closed, Meta refuses it with error `131047`.

Official pages (read on 2026-12-18):

- [Customer service windows](https://developers.facebook.com/documentation/business-messaging/whatsapp/messages/send-messages#customer-service-windows)
- [How calling changes the 24-hour window](https://developers.facebook.com/documentation/business-messaging/whatsapp/calling/pricing#how-calling-changes-the-24-hour-customer-service-window)
- [Free entry point window](https://developers.facebook.com/documentation/business-messaging/whatsapp/pricing#free-entry-point-window-fep)
- [Non-template messages](https://developers.facebook.com/documentation/business-messaging/whatsapp/pricing/non-template-messages)

## Where each thing is

Everything is in `app/services/whatsapp/service_window/`:

| File | Job |
| --- | --- |
| `policy.rb` | What Meta allows for each event, with the official page. The ceiling: nothing goes past it. |
| `settings.rb` | What the Super Admin chose, always cut to the limits of `policy.rb`. |
| `settings_change.rb` | Validates and saves a change together with its history. |
| `recorder.rb` | The only writer of the window. |
| `saved_calls.rb` | Passes to the recorder the calls stored before the window had its own record. Safe to run again. |
| `state.rb` | The only place that calculates the window. `Conversation#can_reply?` gets here through `Conversations::MessageWindowService`. |
| `ending_soon.rb` | The conversations whose window closes within the next hour, for the card of the overview and the list it opens. The same answer as `state.rb`, asked to the database. |
| `status_webhook.rb` | Reads the Free Entry Point that Meta confirms in the status webhook. |
| `notifier.rb` | Tells the open screens that the window changed. |

Tables: `whatsapp_service_windows` (one per customer and number) and `whatsapp_service_window_events` (calls, ads, Free Entry
Points and the messages that opened a window). Times are in UTC; only the screen converts them.

Super Admin: Settings > WhatsApp window. The choices are in the installation config `WHATSAPP_SERVICE_WINDOW_SETTINGS`,
valid at once. The history is in `audits`, without an account.

## The agent's screen

`can_reply` stays the answer to "can I write?". Conversations with a WhatsApp window also get `messaging_window` (API and
ActionCable, not the webhooks), and `MessagingWindowBadge.vue` shows it in the conversation header, beside the call button: a
short badge with the time left or "closed", and a small box with the details, the way to the templates and the ad period. The event `conversation.messaging_window_updated` brings a change without reloading. When the
time is over the screen closes by itself, but who decides is always the server: `Whatsapp::SendOnWhatsappService` and
`Twilio::SendOnTwilioService` refuse a free message outside the window, whatever the origin (screen, API, automation, bot, campaign or job).

## When Meta changes a rule

1. Read the official page again. Without a page that says it, the event stays `basis: :not_confirmed` and blocked.
2. Change the event in `Policy::EVENTS` (`allowed`, `locked`, `basis`, `source`) and `Policy::REVIEWED_ON`.
3. Change the limits in `Policy::STANDARD_HOURS` or `Policy::FREE_ENTRY_POINT_HOURS` if the duration changed.
4. Update `policy_notes` in `config/locales/whatsapp_service_window.*.yml` and the page list above.
5. Run `spec/services/whatsapp/service_window*` and `spec/controllers/super_admin/whatsapp_service_windows_controller_spec.rb`.

A new event also needs its name in `events` of the locales and a call in `recorder.rb`. A new path that sends WhatsApp messages
must ask `Conversation#can_reply?`, never calculate the 24 hours by itself.

## Known limits

- A contact without any recorded event uses the previous calculation: 24 hours from the last incoming message. The calls
  stored before the tables existed were passed to the recorder once (`saved_calls.rb`).
- Meta does not say what an outgoing call that nobody answered does, nor an ad click without a message. Both change nothing.
- Calls of an inbox with WhatsApp calls off are not stored, so they do not open the window here even though Meta opens it.
  The error is on the safe side: a template is asked when a free message would be accepted.
- Twilio does not tell when a Free Entry Point starts, so on those numbers the ad is identified but never confirmed.
- With the automatic control off, calls do not count and the duration is 24 hours, as before this feature.
- WAHA (WhatsApp Web) has no window, and this feature does not touch it.

# Third-party notices

Code in this fork adapted from other open source projects, with their licenses.

## DeskVoice

- Project: DeskVoice (https://github.com/DeskLabs-OpenSource/DeskVoice), commit 8ae1993
- Used in: `app/services/twilio_voice/ai/session.rb` (Realtime session configuration for G.711 u-law,
  interruption with Twilio marks, `clear` and `conversation.item.truncate`, usage accounting) and
  `app/services/twilio_voice/ai/pricing.rb` (cost from the `usage` of `response.done`).
  The logic was ported from TypeScript (`packages/voice-engine/src/engines/openai-realtime.ts`) to Ruby.
  `app/services/twilio_voice/ai/message.rb` follows the DeskVoice idea of sending an unanswered
  transfer back to the AI to take a message (behaviour only, written from scratch for this fork).
- License: MIT

```
MIT License

Copyright (c) 2026 Rafael Melgaço e contribuidores

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

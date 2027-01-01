<script setup>
import { computed, onBeforeUnmount, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import { aiErrorLabel, formatUsd } from '../../../settings/crmAi/helpers';
import { apiErrorMessage } from '../helpers';
import { toolStepText } from '../tools';

// A made-up conversation with the agent. The server asks the AI for real, with
// the key and the credits of the account, but nothing is sent to a customer and
// no action happens: the screen only says what the agent would do.
const props = defineProps({
  agentId: { type: [Number, String], required: true },
  // What is on the form, saved or not.
  config: { type: Object, required: true },
  isPublished: { type: Boolean, default: true },
});

const { t, locale } = useI18n();

const MAX_LENGTH = 2000;
// The server stops offering transfers before this; it only ends a wrong loop.
const MAX_TURNS = 5;

// { role: 'user', content } or { role: 'assistant', content, result }. What came
// from a file also has kind ('audio', 'photo', 'pdf' or 'video') and the name of
// the file. A photo, a PDF and a video have their token (photo, pdf, video), and
// a photo its address on the screen (url).
const entries = ref([]);
const text = ref('');
const fileInput = ref(null);
// File waiting to be sent: { file, kind, name, url }.
const attached = ref(null);
const isSending = ref(false);
const errorMessage = ref('');
const answeringId = ref(null);

// After a hand-off the AI goes quiet, as in a real conversation.
const isOver = computed(() =>
  entries.value.some(entry => entry.result?.handoff)
);
const totalCost = computed(() =>
  entries.value.reduce(
    (sum, { result, reading }) =>
      sum + (result?.cost_cents || 0) + (reading?.cost_cents || 0),
    0
  )
);
const money = cents => formatUsd(cents, locale.value);

// What the agent that received the conversation reads is not known here: all
// are offered, and the server tells when it is off there.
const hearsAudio = computed(() =>
  Boolean(props.config.hear_audio || answeringId.value)
);
const seesPhotos = computed(() =>
  Boolean(props.config.see_images || answeringId.value)
);
const readsPdfs = computed(() =>
  Boolean(props.config.read_pdfs || answeringId.value)
);
const seesVideos = computed(() =>
  Boolean(props.config.see_videos || answeringId.value)
);
const fileKinds = computed(() =>
  [
    hearsAudio.value && {
      accept: 'audio/*',
      label: t('CRM_AI_AGENTS.TEST.ATTACH_AUDIO'),
    },
    seesPhotos.value && {
      accept: 'image/*',
      label: t('CRM_AI_AGENTS.TEST.ATTACH_PHOTO'),
    },
    readsPdfs.value && {
      accept: 'application/pdf,.pdf',
      label: t('CRM_AI_AGENTS.TEST.ATTACH_PDF'),
    },
    seesVideos.value && {
      accept: 'video/*',
      label: t('CRM_AI_AGENTS.TEST.ATTACH_VIDEO'),
    },
  ].filter(Boolean)
);
const accept = computed(() =>
  fileKinds.value.map(kind => kind.accept).join(',')
);
const attachLabel = computed(() =>
  fileKinds.value.length > 1
    ? t('CRM_AI_AGENTS.TEST.ATTACH_FILE')
    : fileKinds.value[0]?.label
);

const FILE_ICONS = {
  audio: 'i-lucide-mic',
  pdf: 'i-lucide-file-text',
  video: 'i-lucide-video',
};
// Browsers also call some audio files a video: without "sees videos" those are
// audios, as the server takes them.
const kindOf = file => {
  if (file.type.startsWith('image/')) return 'photo';
  if (file.type.startsWith('video/') && seesVideos.value) return 'video';
  const isPdf = file.type === 'application/pdf' || /\.pdf$/i.test(file.name);
  return isPdf ? 'pdf' : 'audio';
};

// The photos on the screen are addresses in the memory of the browser.
const forget = items =>
  items.forEach(item => item?.url && URL.revokeObjectURL(item.url));
const detach = () => {
  forget([attached.value]);
  attached.value = null;
};
const attach = event => {
  const [file] = event.target.files;
  // The same file can be chosen again.
  event.target.value = '';
  if (!file) return;

  detach();
  const kind = kindOf(file);
  attached.value = {
    file,
    kind,
    name: file.name,
    url: kind === 'photo' ? URL.createObjectURL(file) : '',
  };
};
onBeforeUnmount(() => forget([attached.value, ...entries.value]));

const restart = () => {
  detach();
  forget(entries.value);
  entries.value = [];
  answeringId.value = null;
  errorMessage.value = '';
};

const messages = () =>
  entries.value
    .filter(entry => entry.content || entry.kind)
    .map(({ role, content, kind, photo, pdf, video }) => {
      if (kind === 'audio') return { role, content, kind };
      if (video) return { role, content, video };
      if (pdf) return { role, content, pdf };
      return photo ? { role, content, photo } : { role, content };
    });

const ask = async (transfers = 0) => {
  const { data } = await CrmAiAgentsAPI.test(props.agentId, {
    messages: messages(),
    config: props.config,
    answering_id: answeringId.value,
    transfers,
  });
  const result = data.payload;
  entries.value.push({
    role: 'assistant',
    content: result.reply || '',
    result,
  });
  if (!result.transfer || transfers >= MAX_TURNS) return;

  answeringId.value = result.transfer.agent_id;
  await ask(transfers + 1);
};

// What the customer sends at once: a photo, PDF or video takes the text along,
// the audio and the text are two messages.
const newEntries = (content, media) => {
  const written = { role: 'user', content };
  if (!media) return [written];
  const { kind, name, url } = media;
  if (kind !== 'audio') return [{ ...written, kind, name, url }];
  const audio = { role: 'user', content: '', kind, name };
  return content ? [audio, written] : [audio];
};

// False when a person was called instead: the AI could not read the file.
const read = async (media, index) => {
  const { data } = await CrmAiAgentsAPI.testMedia(props.agentId, {
    file: media.file,
    config: props.config,
    answeringId: answeringId.value,
  });
  const reading = data.payload;
  if (reading.handoff) {
    entries.value.push({ role: 'assistant', content: '', result: reading });
    return false;
  }
  // A video file with only sound is heard as an audio.
  if (media.kind === 'video' && reading.kind === 'audio') {
    const { content } = entries.value[index];
    entries.value.splice(
      index,
      1,
      ...newEntries(content, { ...media, kind: 'audio' })
    );
  }
  const entry = entries.value[index];
  entry.reading = reading;
  entry.photo = reading.photo;
  entry.pdf = reading.pdf;
  entry.video = reading.video;
  if (entry.kind === 'audio') entry.content = reading.text;
  return true;
};

const send = async () => {
  const content = text.value.trim();
  const media = attached.value;
  if (!(content || media) || isSending.value || isOver.value) return;

  const before = entries.value.length;
  const answeringBefore = answeringId.value;
  isSending.value = true;
  errorMessage.value = '';
  entries.value.push(...newEntries(content, media));
  text.value = '';
  attached.value = null;
  try {
    if (!media || (await read(media, before))) await ask();
  } catch (error) {
    // Nothing was answered: the message and the file go back to the box.
    entries.value.splice(before);
    answeringId.value = answeringBefore;
    text.value = content;
    attached.value = media;
    errorMessage.value = apiErrorMessage(
      error,
      t('CRM_AI_AGENTS.GENERIC_ERROR')
    );
  } finally {
    isSending.value = false;
  }
};

const ACTION_LABELS = {
  move_card: () => t('CRM_AI_AGENTS.CAPABILITIES.MOVE_CARD'),
  open_case: () => t('CRM_AI_AGENTS.CAPABILITIES.OPEN_CASE'),
  schedule_followup: () => t('CRM_AI_AGENTS.CAPABILITIES.SCHEDULE_FOLLOWUP'),
};
const actionText = ({ action, detail, valid }) => {
  const name = ACTION_LABELS[action]?.() || action;
  return valid
    ? t('CRM_AI_AGENTS.TEST.ACTION', { action: name, detail })
    : t('CRM_AI_AGENTS.TEST.ACTION_INVALID', { action: name });
};

const REASONS = {
  customer_asked: () => t('CRM_AI_AGENTS.REASONS.CUSTOMER_ASKED'),
  requested_by_ai: () => t('CRM_AI_AGENTS.REASONS.REQUESTED_BY_AI'),
  ai_unavailable: () => t('CRM_AI_AGENTS.REASONS.AI_UNAVAILABLE'),
  possible_spam: () => t('CRM_AI_AGENTS.REASONS.POSSIBLE_SPAM'),
  possible_bot: () => t('CRM_AI_AGENTS.REASONS.POSSIBLE_BOT'),
  audio_unread: () => t('CRM_AI_AGENTS.REASONS.AUDIO_UNREAD'),
  photo_unread: () => t('CRM_AI_AGENTS.REASONS.PHOTO_UNREAD'),
  pdf_unread: () => t('CRM_AI_AGENTS.REASONS.PDF_UNREAD'),
  video_unread: () => t('CRM_AI_AGENTS.REASONS.VIDEO_UNREAD'),
  tool_failed: () => t('CRM_AI_AGENTS.REASONS.TOOL_FAILED'),
};

const OWN_ERRORS = {
  empty_reply: () => t('CRM_AI_AGENTS.TEST.ERROR_EMPTY'),
  invalid_transfer: () => t('CRM_AI_AGENTS.TEST.ERROR_TRANSFER'),
  audio_not_accepted: () =>
    t('CRM_AI_AGENTS.TEST.MEDIA_ERRORS.AUDIO_NOT_ACCEPTED'),
  audio_too_big: () => t('CRM_AI_AGENTS.TEST.MEDIA_ERRORS.AUDIO_TOO_BIG'),
  audio_too_long: () => t('CRM_AI_AGENTS.TEST.MEDIA_ERRORS.AUDIO_TOO_LONG'),
  audio_format: () => t('CRM_AI_AGENTS.TEST.MEDIA_ERRORS.AUDIO_FORMAT'),
  audio_unreadable: () => t('CRM_AI_AGENTS.TEST.MEDIA_ERRORS.AUDIO_UNREADABLE'),
  photo_not_accepted: () =>
    t('CRM_AI_AGENTS.TEST.MEDIA_ERRORS.PHOTO_NOT_ACCEPTED'),
  photo_too_big: () => t('CRM_AI_AGENTS.TEST.MEDIA_ERRORS.PHOTO_TOO_BIG'),
  photo_format: () => t('CRM_AI_AGENTS.TEST.MEDIA_ERRORS.PHOTO_FORMAT'),
  photo_unreadable: () => t('CRM_AI_AGENTS.TEST.MEDIA_ERRORS.PHOTO_UNREADABLE'),
  pdf_not_accepted: () => t('CRM_AI_AGENTS.TEST.MEDIA_ERRORS.PDF_NOT_ACCEPTED'),
  pdf_too_big: () => t('CRM_AI_AGENTS.TEST.MEDIA_ERRORS.PDF_TOO_BIG'),
  pdf_too_long: () => t('CRM_AI_AGENTS.TEST.MEDIA_ERRORS.PDF_TOO_LONG'),
  pdf_password: () => t('CRM_AI_AGENTS.TEST.MEDIA_ERRORS.PDF_PASSWORD'),
  pdf_scan: () => t('CRM_AI_AGENTS.TEST.MEDIA_ERRORS.PDF_SCAN'),
  pdf_unreadable: () => t('CRM_AI_AGENTS.TEST.MEDIA_ERRORS.PDF_UNREADABLE'),
  video_not_accepted: () =>
    t('CRM_AI_AGENTS.TEST.MEDIA_ERRORS.VIDEO_NOT_ACCEPTED'),
  video_too_big: () => t('CRM_AI_AGENTS.TEST.MEDIA_ERRORS.VIDEO_TOO_BIG'),
  video_too_long: () => t('CRM_AI_AGENTS.TEST.MEDIA_ERRORS.VIDEO_TOO_LONG'),
  video_format: () => t('CRM_AI_AGENTS.TEST.MEDIA_ERRORS.VIDEO_FORMAT'),
  video_unreadable: () => t('CRM_AI_AGENTS.TEST.MEDIA_ERRORS.VIDEO_UNREADABLE'),
  tool_failed: () => t('CRM_AI_TOOLS.RUN.FAILED'),
};
const errorText = code => OWN_ERRORS[code]?.() || aiErrorLabel(t, code);

const usageText = result => {
  const usage = {
    model: result.model,
    input: result.input_tokens,
    output: result.output_tokens,
    cost: money(result.cost_cents),
    seconds: new Intl.NumberFormat(locale.value.replace('_', '-'), {
      maximumFractionDigits: 1,
    }).format((result.latency_ms || 0) / 1000),
  };
  // What is spent reading a video is the transcription of its sound.
  return ['audio', 'video'].includes(result.kind)
    ? t('CRM_AI_AGENTS.TEST.AUDIO_USAGE', usage)
    : t('CRM_AI_AGENTS.TEST.USAGE', usage);
};
</script>

<template>
  <section data-testid="ai-agent-test" class="flex flex-col gap-4">
    <div
      class="flex items-start gap-3 px-4 py-3 text-sm rounded-xl bg-n-amber-3 text-n-amber-12"
    >
      <Icon icon="i-lucide-flask-conical" class="mt-0.5 size-4 shrink-0" />
      <div class="flex flex-col min-w-0 gap-1">
        <p class="mb-0">{{ t('CRM_AI_AGENTS.TEST.NOTICE') }}</p>
        <p v-if="!isPublished" data-testid="ai-agent-test-draft" class="mb-0">
          {{ t('CRM_AI_AGENTS.TEST.USING_FORM') }}
        </p>
      </div>
    </div>

    <p
      v-if="!entries.length"
      class="py-6 mb-0 text-sm text-center text-n-slate-11"
    >
      {{ t('CRM_AI_AGENTS.TEST.EMPTY') }}
    </p>
    <ol v-else class="flex flex-col gap-4 m-0 list-none" aria-live="polite">
      <li
        v-for="(entry, index) in entries"
        :key="index"
        data-testid="ai-agent-test-entry"
        class="flex flex-col min-w-0 gap-1"
        :class="entry.role === 'user' ? 'items-end' : 'items-start'"
      >
        <span class="text-xs break-words text-n-slate-11">
          {{
            entry.role === 'user'
              ? t('CRM_AI_AGENTS.TEST.CUSTOMER')
              : entry.result.agent_name
          }}
        </span>
        <img
          v-if="entry.url"
          :src="entry.url"
          :alt="t('CRM_AI_AGENTS.TEST.PHOTO')"
          data-testid="ai-agent-test-photo"
          class="object-contain max-w-[90%] rounded-xl max-h-48"
        />
        <span
          v-if="FILE_ICONS[entry.kind]"
          :data-testid="`ai-agent-test-${entry.kind}`"
          class="flex items-center max-w-[90%] min-w-0 gap-1 text-xs text-n-slate-11"
        >
          <Icon :icon="FILE_ICONS[entry.kind]" class="size-3.5 shrink-0" />
          <span class="min-w-0 [overflow-wrap:anywhere]">{{ entry.name }}</span>
        </span>
        <p
          v-if="entry.kind === 'audio' && entry.reading && !entry.content"
          class="mb-0 text-sm text-n-slate-11"
        >
          {{ t('CRM_AI_AGENTS.TEST.AUDIO_SILENT') }}
        </p>
        <p
          v-if="entry.kind === 'video' && entry.reading"
          data-testid="ai-agent-test-heard"
          class="max-w-[90%] mb-0 text-xs break-words text-end text-n-slate-11"
        >
          {{
            entry.reading.text
              ? t('CRM_AI_AGENTS.TEST.VIDEO_HEARD', {
                  text: entry.reading.text,
                })
              : t('CRM_AI_AGENTS.TEST.VIDEO_NO_WORDS')
          }}
        </p>
        <p
          v-if="entry.content"
          class="max-w-[90%] px-3 py-2 mb-0 text-sm whitespace-pre-wrap break-words rounded-xl text-n-slate-12"
          :class="entry.role === 'user' ? 'bg-n-blue-3' : 'bg-n-slate-3'"
        >
          {{ entry.content }}
        </p>
        <p
          v-if="entry.reading?.model"
          data-testid="ai-agent-test-audio-usage"
          class="text-end max-w-full mb-0 text-xs break-words text-n-slate-11"
        >
          {{ usageText(entry.reading) }}
        </p>
        <div
          v-if="entry.result"
          class="flex flex-col max-w-full min-w-0 gap-1 text-sm break-words text-n-slate-12"
        >
          <p
            v-if="entry.result.error"
            data-testid="ai-agent-test-result-error"
            class="mb-0 text-n-ruby-11"
          >
            {{ errorText(entry.result.error) }}
          </p>
          <div
            v-for="(consult, position) in entry.result.consults"
            :key="`consult-${position}`"
            data-testid="ai-agent-test-consult"
            class="flex flex-col gap-1"
          >
            <p class="mb-0">
              {{
                t('CRM_AI_AGENTS.TEST.CONSULT', {
                  name: consult.agent_name,
                  question: consult.question,
                })
              }}
            </p>
            <p class="mb-0 text-xs text-n-slate-11">
              {{
                consult.answer
                  ? t('CRM_AI_AGENTS.TEST.CONSULT_ANSWER', {
                      name: consult.agent_name,
                      answer: consult.answer,
                    })
                  : t('CRM_AI_AGENTS.TEST.CONSULT_ERROR', {
                      name: consult.agent_name,
                    })
              }}
            </p>
          </div>
          <p
            v-if="entry.result.transfer"
            data-testid="ai-agent-test-transfer"
            class="mb-0"
          >
            {{
              t('CRM_AI_AGENTS.TEST.TRANSFER', {
                name: entry.result.transfer.agent_name,
              })
            }}
            <span
              v-if="entry.result.transfer.summary"
              class="block text-xs text-n-slate-11"
            >
              {{ entry.result.transfer.summary }}
            </span>
          </p>
          <div
            v-if="entry.result.handoff"
            data-testid="ai-agent-test-handoff"
            class="flex flex-col gap-1"
          >
            <p class="mb-0">
              {{
                t('CRM_AI_AGENTS.TEST.HANDOFF', {
                  reason:
                    REASONS[entry.result.handoff.reason]?.() ||
                    entry.result.handoff.reason,
                })
              }}
            </p>
            <p
              v-if="entry.result.handoff.message"
              class="mb-0 text-xs text-n-slate-11"
            >
              {{
                t('CRM_AI_AGENTS.TEST.HANDOFF_MESSAGE', {
                  text: entry.result.handoff.message,
                })
              }}
            </p>
            <p
              v-if="entry.result.handoff.summary"
              class="mb-0 text-xs text-n-slate-11"
            >
              {{
                t('CRM_AI_AGENTS.TEST.HANDOFF_SUMMARY', {
                  text: entry.result.handoff.summary,
                })
              }}
            </p>
          </div>
          <p
            v-for="(step, position) in entry.result.tools"
            :key="`tool-${position}`"
            data-testid="ai-agent-test-tool"
            class="mb-0"
          >
            {{ toolStepText(t, step) }}
          </p>
          <p
            v-for="(action, position) in entry.result.actions"
            :key="position"
            data-testid="ai-agent-test-action"
            class="mb-0"
          >
            {{ actionText(action) }}
          </p>
          <p
            v-if="entry.result.model"
            data-testid="ai-agent-test-usage"
            class="mb-0 text-xs text-n-slate-11"
          >
            {{ usageText(entry.result) }}
          </p>
        </div>
      </li>
    </ol>
    <p
      v-if="isSending"
      role="status"
      class="mb-0 text-sm text-n-slate-11 animate-pulse"
    >
      {{ t('CRM_AI_AGENTS.TEST.WRITING') }}
    </p>
    <p
      v-if="isOver"
      data-testid="ai-agent-test-over"
      class="mb-0 text-sm text-n-slate-11"
    >
      {{ t('CRM_AI_AGENTS.TEST.OVER') }}
    </p>
    <p
      v-if="errorMessage"
      role="alert"
      data-testid="ai-agent-test-error"
      class="mb-0 text-sm break-words text-n-ruby-11"
    >
      {{ errorMessage }}
    </p>

    <form class="flex flex-col gap-2" @submit.prevent="send">
      <textarea
        v-model="text"
        data-testid="ai-agent-test-text"
        rows="3"
        :maxlength="MAX_LENGTH"
        :disabled="isOver"
        :aria-label="t('CRM_AI_AGENTS.TEST.PLACEHOLDER')"
        :placeholder="t('CRM_AI_AGENTS.TEST.PLACEHOLDER')"
        class="w-full px-3 py-2 mb-0 text-sm border rounded-lg bg-n-alpha-black2 border-n-weak text-n-slate-12 focus:outline-none focus:border-n-brand disabled:opacity-50"
        @keydown.enter.exact.prevent="send"
      />
      <div
        v-if="attached"
        data-testid="ai-agent-test-attached"
        class="flex items-center max-w-full min-w-0 gap-2 px-2 py-1 text-sm rounded-lg bg-n-alpha-2 text-n-slate-12 w-fit"
      >
        <img
          v-if="attached.url"
          :src="attached.url"
          alt=""
          class="object-cover rounded-md size-10 shrink-0"
        />
        <Icon
          v-else
          :icon="FILE_ICONS[attached.kind]"
          class="size-4 shrink-0"
        />
        <span class="min-w-0 [overflow-wrap:anywhere]">
          {{ attached.name }}
        </span>
        <Button
          data-testid="ai-agent-test-detach"
          icon="i-lucide-x"
          variant="ghost"
          color="slate"
          size="xs"
          type="button"
          class="shrink-0"
          :aria-label="
            t('CRM_AI_AGENTS.TEST.REMOVE_FILE', { name: attached.name })
          "
          @click="detach"
        />
      </div>
      <div class="flex flex-wrap items-center gap-2">
        <template v-if="fileKinds.length">
          <input
            ref="fileInput"
            data-testid="ai-agent-test-file"
            type="file"
            class="hidden"
            :accept="accept"
            @change="attach"
          />
          <Button
            data-testid="ai-agent-test-attach"
            icon="i-lucide-paperclip"
            :label="attachLabel"
            variant="faded"
            color="slate"
            size="sm"
            type="button"
            :disabled="isSending || isOver"
            @click="fileInput.click()"
          />
        </template>
        <Button
          data-testid="ai-agent-test-send"
          :label="t('CRM_AI_AGENTS.TEST.SEND')"
          size="sm"
          type="submit"
          :is-loading="isSending"
          :disabled="isSending || isOver || !(text.trim() || attached)"
        />
        <Button
          v-if="entries.length"
          data-testid="ai-agent-test-restart"
          :label="t('CRM_AI_AGENTS.TEST.RESTART')"
          variant="faded"
          color="slate"
          size="sm"
          type="button"
          :disabled="isSending"
          @click="restart"
        />
        <span
          v-if="totalCost"
          data-testid="ai-agent-test-cost"
          class="text-xs text-n-slate-11"
        >
          {{ t('CRM_AI_AGENTS.TEST.TOTAL', { cost: money(totalCost) }) }}
        </span>
      </div>
    </form>
  </section>
</template>

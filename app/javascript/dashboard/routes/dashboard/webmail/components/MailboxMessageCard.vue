<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { vOnClickOutside } from '@vueuse/components';
import { usePolicy } from 'dashboard/composables/usePolicy';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import DropdownMenu from 'dashboard/components-next/dropdown-menu/DropdownMenu.vue';
import EmailBody from 'dashboard/components-next/message/bubbles/Email/EmailBody.vue';
import { REPLY_MODES } from '../helpers/recipients';
import { deliveryErrorOf, deliveryErrorReason } from '../helpers/deliveryError';
import {
  buildMessageBody,
  buildNoteHtml,
  formatAddressList,
  isFailedMessage,
  isPrivateNote,
  messageRecipients,
  messageSender,
  messageSummary,
  splitAttachments,
} from '../helpers/messageFormat';
import {
  formatFullDate,
  formatListDate,
  messageTimestamp,
} from '../helpers/threadFormat';
import { formatBytes } from 'shared/helpers/FileHelper';
import { adaptEmailHtmlForDark } from '../helpers/darkEmail';
import { useDarkTheme } from '../helpers/useDarkTheme';

const props = defineProps({
  message: { type: Object, required: true },
  thread: { type: Object, required: true },
  expanded: { type: Boolean, default: true },
  // Older messages fold into a one-line summary.
  collapsible: { type: Boolean, default: false },
  // A retry of this failed message is being requested.
  retrying: { type: Boolean, default: false },
  repliable: { type: Boolean, default: true },
  // Position of the file of the provider that is being downloaded.
  downloadingIndex: { type: Number, default: null },
});

const emit = defineEmits(['toggle', 'reply', 'retry', 'download']);

const { t, locale } = useI18n();
const { can } = usePolicy();
const canReply = computed(() => can('conversation_reply'));

const isNote = computed(() => isPrivateNote(props.message));
const isFailed = computed(() => isFailedMessage(props.message));
const deliveryError = computed(() => deliveryErrorOf(props.message));
const failureReason = computed(() => {
  const key = deliveryErrorReason(deliveryError.value);
  return {
    title: t(`WEBMAIL.THREAD.FAILED_REASONS.${key}.TITLE`),
    help: t(`WEBMAIL.THREAD.FAILED_REASONS.${key}.HELP`),
  };
});
const isFailureOpen = ref(false);
const sender = computed(() => messageSender(props.message, props.thread));
const senderName = computed(
  () => sender.value.name || sender.value.email || '?'
);

const body = computed(() => buildMessageBody(props.message));
const noteHtml = computed(() =>
  isNote.value ? buildNoteHtml(props.message) : ''
);
const summary = computed(() => messageSummary(props.message));

// HTML emails: light mode keeps the light sheet; dark mode shows them in the
// theme (light backgrounds and dark text neutralized), with "View original"
// to see this message on the light sheet with its own colors.
const isDarkTheme = useDarkTheme();
const showOriginal = ref(false);
const useSheet = computed(
  () => body.value.hasHtml && (!isDarkTheme.value || showOriginal.value)
);
const isThemedHtml = computed(() => body.value.hasHtml && !useSheet.value);
const emailHtml = computed(() =>
  isThemedHtml.value ? adaptEmailHtmlForDark(body.value.html) : body.value.html
);
const attachments = computed(() => splitAttachments(props.message.attachments));
const hasAttachments = computed(
  () => attachments.value.images.length + attachments.value.files.length > 0
);
// Only emails read from the provider's folders have these: their files are not
// saved here, so they are downloaded on request.
const isRemote = computed(() => Boolean(props.message.remote_attachments));
const remoteFiles = computed(() => props.message.remote_attachments || []);

const recipientLine = computed(() => {
  if (isNote.value) return '';
  const options = {
    ownEmails: [props.thread.inbox_email].filter(Boolean),
    meLabel: t('WEBMAIL.THREAD.ME'),
  };
  const { to, cc, bcc } = messageRecipients(props.message, props.thread);
  const parts = [];
  if (to.length) {
    parts.push(
      t('WEBMAIL.THREAD.TO', { list: formatAddressList(to, options) })
    );
  }
  if (cc.length) {
    parts.push(
      t('WEBMAIL.THREAD.CC', { list: formatAddressList(cc, options) })
    );
  }
  if (bcc.length) {
    parts.push(
      t('WEBMAIL.THREAD.BCC', { list: formatAddressList(bcc, options) })
    );
  }
  return parts.join(', ');
});

const timestamp = computed(() => messageTimestamp(props.message));
const fullDate = computed(() =>
  formatFullDate(timestamp.value, { locale: locale.value })
);
const shortDate = computed(() =>
  formatListDate(timestamp.value, {
    locale: locale.value,
    yesterdayLabel: t('WEBMAIL.LIST.YESTERDAY'),
  })
);
const isoDate = computed(() =>
  timestamp.value ? new Date(timestamp.value * 1000).toISOString() : ''
);

const isMenuOpen = ref(false);
const moreItems = computed(() => [
  {
    label: t('WEBMAIL.THREAD.REPLY_ALL'),
    action: REPLY_MODES.REPLY_ALL,
    value: REPLY_MODES.REPLY_ALL,
    icon: 'i-lucide-reply-all',
  },
  {
    label: t('WEBMAIL.THREAD.FORWARD'),
    action: REPLY_MODES.FORWARD,
    value: REPLY_MODES.FORWARD,
    icon: 'i-lucide-forward',
  },
]);

const reply = mode => {
  isMenuOpen.value = false;
  emit('reply', { mode, message: props.message });
};
</script>

<template>
  <article
    class="rounded-xl border border-n-weak"
    :class="isNote ? 'bg-n-alpha-1' : 'bg-n-solid-1'"
    :data-test="`message-${message.id}`"
  >
    <button
      v-if="!expanded"
      type="button"
      class="flex w-full min-w-0 items-center gap-3 rounded-xl px-4 py-3 text-start hover:bg-n-alpha-1 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
      :aria-label="t('WEBMAIL.THREAD.EXPAND', { name: senderName })"
      :aria-expanded="false"
      data-test="message-expand"
      @click="emit('toggle')"
    >
      <span
        v-if="isNote"
        class="i-lucide-lock size-4 flex-shrink-0 text-n-slate-10"
        aria-hidden="true"
      />
      <Avatar
        v-else
        :name="senderName"
        :src="sender.avatarUrl"
        :size="24"
        rounded-full
      />
      <span class="flex-shrink-0 text-sm font-medium text-n-slate-12">
        {{ isNote ? t('WEBMAIL.THREAD.PRIVATE_NOTE') : senderName }}
      </span>
      <span class="min-w-0 flex-1 truncate text-sm text-n-slate-11">
        {{ summary }}
      </span>
      <span
        v-if="hasAttachments"
        class="i-lucide-paperclip size-4 flex-shrink-0 text-n-slate-10"
        aria-hidden="true"
      />
      <time
        class="flex-shrink-0 whitespace-nowrap text-xs text-n-slate-11"
        :datetime="isoDate"
        :title="fullDate"
      >
        {{ shortDate }}
      </time>
    </button>

    <template v-else>
      <header class="flex items-start gap-3 px-4 pt-4">
        <component
          :is="collapsible ? 'button' : 'div'"
          v-bind="
            collapsible
              ? { type: 'button', 'aria-expanded': true, title: summary }
              : {}
          "
          class="flex min-w-0 flex-1 items-start gap-3 text-start"
          :class="{
            'rounded-lg focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand':
              collapsible,
          }"
          data-test="message-header"
          @click="collapsible && emit('toggle')"
        >
          <span
            v-if="isNote"
            class="grid size-9 flex-shrink-0 place-items-center rounded-full bg-n-alpha-2"
            aria-hidden="true"
          >
            <span class="i-lucide-lock size-4 text-n-slate-11" />
          </span>
          <Avatar
            v-else
            :name="senderName"
            :src="sender.avatarUrl"
            :size="36"
            rounded-full
          />
          <span class="flex min-w-0 flex-1 flex-col gap-0.5">
            <span
              v-if="isNote"
              class="flex flex-wrap items-baseline gap-x-2 text-sm"
              data-test="private-note-title"
            >
              <span class="font-medium text-n-slate-12">
                {{ t('WEBMAIL.THREAD.PRIVATE_NOTE') }}
              </span>
              <span class="text-n-slate-11">
                {{ t('WEBMAIL.THREAD.PRIVATE_NOTE_BY', { name: senderName }) }}
              </span>
            </span>
            <span
              v-else
              class="flex min-w-0 flex-wrap items-baseline gap-x-2 text-sm"
            >
              <span class="font-medium text-n-slate-12">{{ senderName }}</span>
              <span
                v-if="sender.email && sender.email !== senderName"
                class="min-w-0 break-words text-n-slate-11"
                data-test="message-sender-email"
              >
                &lt;{{ sender.email }}&gt;
              </span>
            </span>
            <span
              v-if="recipientLine"
              class="min-w-0 break-words text-sm text-n-slate-11"
              data-test="message-recipients"
            >
              {{ recipientLine }}
            </span>
          </span>
        </component>
        <button
          v-if="isFailed"
          type="button"
          class="inline-flex h-6 flex-shrink-0 items-center gap-1 rounded-md bg-n-ruby-3 px-2 text-xs font-medium text-n-ruby-11 hover:bg-n-ruby-4 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-ruby-9"
          :title="`${failureReason.title}. ${failureReason.help}`"
          :aria-expanded="isFailureOpen"
          :aria-controls="`message-failure-${message.id}`"
          data-test="message-failed"
          @click="isFailureOpen = !isFailureOpen"
        >
          <span class="i-lucide-circle-alert size-3.5" aria-hidden="true" />
          {{ t('WEBMAIL.THREAD.FAILED') }}
          <span
            class="size-3.5"
            :class="
              isFailureOpen ? 'i-lucide-chevron-up' : 'i-lucide-chevron-down'
            "
            aria-hidden="true"
          />
        </button>
        <time
          class="hidden flex-shrink-0 whitespace-nowrap pt-0.5 text-xs text-n-slate-11 sm:block"
          :datetime="isoDate"
          :title="fullDate"
        >
          {{ fullDate }}
        </time>
        <div
          v-if="!isNote && canReply && repliable"
          class="flex flex-shrink-0 items-center gap-0.5"
        >
          <Button
            type="button"
            icon="i-lucide-reply"
            variant="ghost"
            color="slate"
            size="xs"
            :aria-label="t('WEBMAIL.THREAD.REPLY')"
            :title="t('WEBMAIL.THREAD.REPLY')"
            data-test="message-reply"
            @click="reply(REPLY_MODES.REPLY)"
          />
          <div v-on-click-outside="() => (isMenuOpen = false)" class="relative">
            <Button
              type="button"
              icon="i-lucide-ellipsis-vertical"
              variant="ghost"
              color="slate"
              size="xs"
              :aria-label="t('WEBMAIL.THREAD.MESSAGE_ACTIONS')"
              :title="t('WEBMAIL.THREAD.MESSAGE_ACTIONS')"
              :aria-expanded="isMenuOpen"
              data-test="message-more"
              @click="isMenuOpen = !isMenuOpen"
            />
            <DropdownMenu
              v-if="isMenuOpen"
              :menu-items="moreItems"
              class="top-full mt-1 min-w-48 ltr:right-0 rtl:left-0"
              data-test="message-more-menu"
              @action="reply($event.action)"
            />
          </div>
        </div>
      </header>
      <time
        class="block px-4 pt-1 text-xs text-n-slate-11 sm:hidden"
        :datetime="isoDate"
      >
        {{ fullDate }}
      </time>

      <section
        v-if="isFailed && isFailureOpen"
        :id="`message-failure-${message.id}`"
        class="mx-4 mt-3 flex flex-col gap-2 rounded-lg border border-n-ruby-5 bg-n-ruby-2 px-3 py-2 text-sm text-n-slate-12"
        role="region"
        :aria-label="t('WEBMAIL.THREAD.FAILED_DETAILS')"
        data-test="message-failure"
      >
        <p class="font-medium text-n-ruby-11" data-test="message-failure-title">
          {{ failureReason.title }}
        </p>
        <p class="text-n-slate-11" data-test="message-failure-help">
          {{ failureReason.help }}
        </p>
        <details v-if="deliveryError" class="text-xs text-n-slate-11">
          <summary class="cursor-pointer">
            {{ t('WEBMAIL.THREAD.FAILED_TECHNICAL') }}
          </summary>
          <code
            class="mt-1 block whitespace-pre-wrap break-all"
            data-test="message-failure-error"
          >
            {{ deliveryError }}
          </code>
        </details>
        <div v-if="canReply">
          <Button
            type="button"
            icon="i-lucide-refresh-cw"
            color="ruby"
            size="xs"
            :label="
              retrying
                ? t('WEBMAIL.THREAD.RETRYING')
                : t('WEBMAIL.THREAD.RETRY')
            "
            :is-loading="retrying"
            :disabled="retrying"
            data-test="message-retry"
            @click="emit('retry', message)"
          />
        </div>
      </section>

      <div class="min-w-0 px-4 pb-4 pt-3 text-n-slate-12">
        <span
          v-if="isNote"
          v-dompurify-html="noteHtml"
          class="prose prose-bubble block"
          data-test="note-body"
        />
        <span
          v-else-if="body.formattedHtml"
          v-dompurify-html="body.formattedHtml"
          class="prose prose-bubble block"
          data-test="formatted-body"
        />
        <template v-else>
          <div
            :class="{
              'n-light-scope webmail-email-sheet': useSheet,
              'webmail-email-themed': isThemedHtml,
            }"
            :data-test="
              useSheet
                ? 'email-sheet'
                : isThemedHtml
                  ? 'email-themed'
                  : 'email-text'
            "
          >
            <EmailBody
              :html="emailHtml"
              :text="body.text"
              :is-forwarded="body.isForwarded"
              :allow-inline-images="isRemote"
              :render-key="`${message.id}-${isThemedHtml ? 'dark' : 'sheet'}`"
            />
          </div>
          <button
            v-if="body.hasHtml && isDarkTheme"
            type="button"
            class="mt-2 inline-flex items-center gap-1 rounded px-1 text-xs text-n-slate-11 hover:text-n-slate-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
            :title="showOriginal ? '' : t('WEBMAIL.THREAD.VIEW_ORIGINAL_HINT')"
            :aria-pressed="showOriginal"
            data-test="email-view-original"
            @click="showOriginal = !showOriginal"
          >
            <span
              class="size-3.5"
              :class="showOriginal ? 'i-lucide-moon' : 'i-lucide-sun'"
              aria-hidden="true"
            />
            {{
              showOriginal
                ? t('WEBMAIL.THREAD.VIEW_THEMED')
                : t('WEBMAIL.THREAD.VIEW_ORIGINAL')
            }}
          </button>
        </template>
      </div>

      <section
        v-if="hasAttachments"
        class="flex flex-col gap-3 border-t border-n-weak px-4 py-3"
        :aria-label="t('WEBMAIL.THREAD.ATTACHMENTS')"
        data-test="message-attachments"
      >
        <ul
          v-if="attachments.images.length"
          class="flex flex-wrap gap-2 list-none"
        >
          <li v-for="image in attachments.images" :key="image.id">
            <a
              :href="image.url"
              target="_blank"
              rel="noopener noreferrer"
              class="block overflow-hidden rounded-lg border border-n-weak focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
              :title="t('WEBMAIL.THREAD.OPEN_ATTACHMENT', { name: image.name })"
            >
              <img
                :src="image.thumbUrl"
                :alt="image.name"
                loading="lazy"
                class="size-24 object-cover"
              />
            </a>
          </li>
        </ul>
        <ul
          v-if="attachments.files.length"
          class="flex min-w-0 flex-wrap gap-2 list-none"
        >
          <li
            v-for="file in attachments.files"
            :key="file.id"
            class="min-w-0 max-w-full"
          >
            <a
              :href="file.url"
              target="_blank"
              rel="noopener noreferrer"
              download
              class="inline-flex min-h-9 max-w-full items-center gap-2 rounded-lg border border-n-weak bg-n-alpha-1 px-3 py-1.5 text-sm text-n-slate-12 hover:bg-n-alpha-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
              :title="t('WEBMAIL.THREAD.OPEN_ATTACHMENT', { name: file.name })"
              data-test="attachment-file"
            >
              <span
                class="i-lucide-file size-4 flex-shrink-0 text-n-slate-11"
                aria-hidden="true"
              />
              <span
                class="min-w-0 break-words"
                data-test="attachment-file-name"
              >
                {{ file.name }}
              </span>
              <span
                class="i-lucide-download size-4 flex-shrink-0 text-n-slate-11"
                aria-hidden="true"
              />
            </a>
          </li>
        </ul>
      </section>
      <section
        v-if="remoteFiles.length"
        class="border-t border-n-weak px-4 py-3"
        :aria-label="t('WEBMAIL.THREAD.ATTACHMENTS')"
        data-test="remote-attachments"
      >
        <ul class="flex min-w-0 flex-wrap gap-2 list-none">
          <li
            v-for="file in remoteFiles"
            :key="file.index"
            class="min-w-0 max-w-full"
          >
            <button
              type="button"
              class="inline-flex min-h-9 max-w-full items-center gap-2 rounded-lg border border-n-weak bg-n-alpha-1 px-3 py-1.5 text-start text-sm text-n-slate-12 hover:bg-n-alpha-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand disabled:opacity-60"
              :title="t('WEBMAIL.REMOTE.DOWNLOAD', { name: file.name })"
              :disabled="downloadingIndex !== null"
              :data-test="`remote-attachment-${file.index}`"
              @click="emit('download', file)"
            >
              <span
                class="i-lucide-file size-4 flex-shrink-0 text-n-slate-11"
                aria-hidden="true"
              />
              <span class="min-w-0 break-words">{{ file.name }}</span>
              <span class="flex-shrink-0 text-xs text-n-slate-11">
                {{ formatBytes(file.size, 1) }}
              </span>
              <span
                class="size-4 flex-shrink-0 text-n-slate-11"
                :class="
                  downloadingIndex === file.index
                    ? 'i-lucide-loader-circle animate-spin'
                    : 'i-lucide-download'
                "
                aria-hidden="true"
              />
            </button>
          </li>
        </ul>
      </section>
    </template>
  </article>
</template>

<style lang="scss">
// HTML emails are designed for a white page (like Gmail): show them on a light
// sheet with the light palette, so dark inline colors stay readable in dark
// mode. Plain text emails follow the theme.
.webmail-email-sheet {
  color-scheme: light;
  overflow-x: auto;
  border-radius: 0.5rem;
  border: 1px solid rgb(var(--slate-4));
  background: rgb(255 255 255);
  color: rgb(var(--slate-12));
  padding: 1rem 1.25rem;

  .letter-render {
    font-size: 0.9375rem;
    line-height: 1.6;
  }

  img {
    max-width: 100%;
    height: auto;
  }
}

// Dark mode: the HTML email follows the theme. darkEmail.js already dropped
// light backgrounds and dark text; here the base text, links and tables get
// the theme colors. Images are never inverted.
.webmail-email-themed {
  overflow-x: auto;
  color: rgb(var(--slate-12));

  .letter-render {
    font-size: 0.9375rem;
    line-height: 1.6;
    color: rgb(var(--slate-12));
    background: transparent;
  }

  a {
    color: rgb(var(--blue-11));
  }

  td,
  th {
    border-color: rgb(var(--slate-6));
  }

  hr {
    border-color: rgb(var(--slate-6));
  }

  img {
    max-width: 100%;
    height: auto;
  }
}
</style>

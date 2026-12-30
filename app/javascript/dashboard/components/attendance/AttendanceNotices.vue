<script setup>
import { computed, nextTick, ref, useTemplateRef, watch } from 'vue';
import { useRouter } from 'vue-router';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useEmitter } from 'dashboard/composables/emitter';
import { useMapGetter } from 'dashboard/composables/store';
import { attendanceErrorText } from 'dashboard/composables/useAttendanceWindows';
import { conversationUrl, frontendURL } from 'dashboard/helper/URLHelper';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import AttendanceNoticesAPI from 'dashboard/api/attendanceNotices';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import AttendancePoints from './AttendancePoints.vue';

// The window that opens by itself: an invitation to accept or refuse, one at a
// time, then what changed in the conversations of this person.
const router = useRouter();
const { t, locale } = useI18n();
const accountId = useMapGetter('getCurrentAccountId');

const dialog = useTemplateRef('dialog');
const content = useTemplateRef('content');
const notices = ref([]);
// "Decidir depois": asked again on the next visit, or from the conversation.
const postponedIds = ref([]);
const errorText = ref('');
const isSaving = ref(false);
const isOpen = ref(false);

const invite = computed(() =>
  notices.value.find(
    notice =>
      notice.kind === 'invite' && !postponedIds.value.includes(notice.id)
  )
);
const news = computed(() =>
  invite.value
    ? []
    : notices.value.filter(
        notice =>
          notice.kind !== 'invite' && !postponedIds.value.includes(notice.id)
      )
);
const shownKey = computed(() => {
  if (invite.value) return `invite-${invite.value.id}`;
  return news.value.length ? 'news' : null;
});

const paramsOf = ({ actor, conversation }) => ({
  name: actor?.name || t('CONVERSATION_ATTENDANCE.NOTICES.SOMEBODY'),
  assignee: conversation.assignee_name || conversation.team_name || '-',
});
const textOf = notice => {
  const kind = notice.kind.toUpperCase();
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  return t(`CONVERSATION_ATTENDANCE.NOTICES.${kind}`, paramsOf(notice));
};
const placeOf = ({ conversation }) =>
  [`#${conversation.id}`, conversation.contact_name, conversation.inbox_name]
    .filter(Boolean)
    .join(' · ');
const timeOf = ({ created_at: seconds }) =>
  new Date(seconds * 1000).toLocaleString(locale.value.replace('_', '-'), {
    dateStyle: 'short',
    timeStyle: 'short',
  });

const title = computed(() => {
  if (!invite.value) return t('CONVERSATION_ATTENDANCE.NOTICES.TITLE');
  return t('CONVERSATION_ATTENDANCE.NOTICES.INVITE', paramsOf(invite.value));
});

let asked = 0;
const load = async () => {
  asked += 1;
  const request = asked;
  if (!accountId.value) return;
  try {
    const { data } = await AttendanceNoticesAPI.get();
    if (request === asked) notices.value = data.payload || [];
  } catch (error) {
    // Asked again at the next change or connection.
  }
};

const reopen = () => {
  postponedIds.value = [];
  return load();
};

watch(shownKey, async key => {
  errorText.value = '';
  if (!key) {
    isOpen.value = false;
    dialog.value.close();
    return;
  }
  if (!isOpen.value) {
    isOpen.value = true;
    dialog.value.open();
  }
  // On the text, so Enter of who was typing accepts nothing.
  await nextTick();
  content.value?.focus();
});

watch(
  accountId,
  () => {
    notices.value = [];
    postponedIds.value = [];
    load();
  },
  { immediate: true }
);
useEmitter(BUS_EVENTS.ATTENDANCE_NOTICE_CHANGED, load);
useEmitter(BUS_EVENTS.WEBSOCKET_RECONNECT, load);

const drop = ids => {
  notices.value = notices.value.filter(({ id }) => !ids.includes(id));
};

const openConversation = id =>
  router.push(frontendURL(conversationUrl({ accountId: accountId.value, id })));

const answer = async isAccepted => {
  const { id, conversation } = invite.value;
  isSaving.value = true;
  errorText.value = '';
  try {
    if (isAccepted) await AttendanceNoticesAPI.accept(id);
    else await AttendanceNoticesAPI.refuse(id);
    drop([id]);
    useAlert(
      isAccepted
        ? t('CONVERSATION_ATTENDANCE.NOTICES.ACCEPTED')
        : t('CONVERSATION_ATTENDANCE.NOTICES.REFUSED')
    );
    if (isAccepted) openConversation(conversation.id);
  } catch (error) {
    errorText.value = attendanceErrorText(
      error,
      t('CONVERSATION_ATTENDANCE.ERROR')
    );
  } finally {
    isSaving.value = false;
  }
};

const postpone = () => {
  postponedIds.value = [...postponedIds.value, invite.value.id];
};

// Esc twice closes a window of the browser whatever it says: that counts as
// "Decidir depois", so the next one still opens.
const onClose = () => {
  if (!isOpen.value) return;
  isOpen.value = false;
  if (invite.value) postpone();
  else
    postponedIds.value = [
      ...postponedIds.value,
      ...news.value.map(({ id }) => id),
    ];
};

const closeNews = async () => {
  const ids = news.value.map(({ id }) => id);
  drop(ids);
  try {
    await AttendanceNoticesAPI.close(ids);
  } catch (error) {
    // Shown again on the next visit.
  }
};

const openFromNews = async id => {
  await closeNews();
  openConversation(id);
};

defineExpose({ reopen });
</script>

<template>
  <Dialog
    ref="dialog"
    overflow-y-auto
    :title="title"
    disable-close
    @close="onClose"
    @confirm="() => {}"
  >
    <div
      ref="content"
      tabindex="-1"
      data-testid="attendance-notices"
      class="flex flex-col min-w-0 gap-4 outline-none"
    >
      <template v-if="invite">
        <div class="flex flex-col min-w-0 gap-1 text-sm">
          <p class="mb-0 font-medium break-words text-n-slate-12">
            {{ placeOf(invite) }}
          </p>
          <p class="mb-0 break-words text-n-slate-11">
            {{
              t('CONVERSATION_ATTENDANCE.NOTICES.INVITE_WITH', {
                assignee: paramsOf(invite).assignee,
                time: timeOf(invite),
              })
            }}
          </p>
        </div>
        <blockquote
          v-if="invite.note"
          class="p-3 m-0 text-sm break-words whitespace-pre-line border-0 rounded-lg bg-n-alpha-2 text-n-slate-12"
        >
          {{ invite.note }}
        </blockquote>
        <AttendancePoints
          :points="[
            t('CONVERSATION_ATTENDANCE.NOTICES.INVITE_ACCEPT'),
            t('CONVERSATION_ATTENDANCE.NOTICES.INVITE_LEAVE'),
          ]"
        />
      </template>
      <ul v-else class="flex flex-col min-w-0 gap-3 m-0 list-none">
        <li
          v-for="notice in news"
          :key="notice.id"
          data-testid="attendance-news"
          class="flex flex-col items-start min-w-0 gap-1 p-3 text-sm rounded-lg bg-n-alpha-2"
        >
          <p class="max-w-full mb-0 font-medium break-words text-n-slate-12">
            {{ textOf(notice) }}
          </p>
          <p class="max-w-full mb-0 break-words text-n-slate-11">
            {{ placeOf(notice) }} · {{ timeOf(notice) }}
          </p>
          <p
            v-if="notice.note"
            class="max-w-full mb-0 break-words whitespace-pre-line text-n-slate-12"
          >
            {{ notice.note }}
          </p>
          <NextButton
            v-if="notice.conversation.can_open"
            link
            sm
            type="button"
            data-testid="attendance-news-open"
            :label="t('CONVERSATION_ATTENDANCE.NOTICES.OPEN')"
            @click="openFromNews(notice.conversation.id)"
          />
        </li>
      </ul>
      <p
        v-if="errorText"
        role="alert"
        data-testid="attendance-error"
        class="mb-0 text-sm break-words text-n-ruby-11"
      >
        {{ errorText }}
      </p>
    </div>
    <template #footer>
      <div v-if="invite" class="flex flex-col w-full gap-3">
        <div class="flex items-center w-full gap-3">
          <NextButton
            faded
            slate
            type="button"
            class="w-full"
            data-testid="attendance-invite-refuse"
            :disabled="isSaving"
            :label="t('CONVERSATION_ATTENDANCE.NOTICES.REFUSE')"
            @click="answer(false)"
          />
          <NextButton
            blue
            type="button"
            class="w-full"
            data-testid="attendance-invite-accept"
            :is-loading="isSaving"
            :disabled="isSaving"
            :label="t('CONVERSATION_ATTENDANCE.NOTICES.ACCEPT')"
            @click="answer(true)"
          />
        </div>
        <NextButton
          link
          slate
          sm
          type="button"
          class="self-center"
          data-testid="attendance-invite-later"
          :disabled="isSaving"
          :label="t('CONVERSATION_ATTENDANCE.NOTICES.LATER')"
          @click="postpone"
        />
      </div>
      <NextButton
        v-else
        blue
        type="button"
        class="w-full"
        data-testid="attendance-news-close"
        :label="t('CONVERSATION_ATTENDANCE.OK')"
        @click="closeNews"
      />
    </template>
  </Dialog>
</template>

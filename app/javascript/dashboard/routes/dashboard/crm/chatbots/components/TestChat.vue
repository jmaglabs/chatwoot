<script setup>
import { computed, nextTick, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import CrmChatbotsAPI from 'dashboard/api/crmChatbots';
import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import { LIMITS, MEDIA_ICONS } from '../helpers/constants';

// Talks to the flow on screen (saved or not) as if it were the customer.
// Nothing is sent to anyone and nothing is changed: labels, fields and stages
// show up as notes. "Skip" ends a pause or the time to answer right away.
const props = defineProps({
  chatbotId: { type: Number, required: true },
  // Returns the flow on screen, as the API wants it.
  getFlow: { type: Function, required: true },
});
const emit = defineEmits(['block', 'problems']);
const { t } = useI18n();

const entries = ref([]);
const state = ref(null);
const phase = ref(null);
const lastOptions = ref([]);
const text = ref('');
const error = ref('');
const isBusy = ref(false);
const hasStarted = ref(false);
const list = ref(null);

const isWaiting = computed(() => Boolean(state.value));

const scrollDown = async () => {
  await nextTick();
  if (list.value) list.value.scrollTop = list.value.scrollHeight;
};

const outcomeText = outcome => {
  if (outcome.kind === 'to_human') {
    const name = [outcome.team, outcome.agent].filter(Boolean).join(' · ');
    return name
      ? t('CRM_CHATBOTS.TEST.OUTCOMES.to_human_named', { name })
      : t('CRM_CHATBOTS.TEST.OUTCOMES.to_human');
  }
  if (outcome.kind === 'failed') {
    return t(`CRM_CHATBOTS.TEST.REASONS.${outcome.reason || 'other'}`);
  }
  return t(`CRM_CHATBOTS.TEST.OUTCOMES.${outcome.kind}`);
};

const show = data => {
  (data.messages || []).forEach(message =>
    entries.value.push({
      kind: 'bot',
      text: message.text || '',
      media: message.media || null,
    })
  );
  (data.notes || []).forEach(note =>
    entries.value.push({ kind: 'note', text: note })
  );
  const last = (data.messages || []).at(-1);
  lastOptions.value = last?.options || [];
  state.value = data.state || null;
  phase.value = data.outcome?.phase || null;
  if (!data.state) {
    entries.value.push({ kind: 'outcome', text: outcomeText(data.outcome) });
    lastOptions.value = [];
  }
  emit('block', data.block_id || null);
};

const call = async (event, reply = null) => {
  isBusy.value = true;
  error.value = '';
  try {
    const { data } = await CrmChatbotsAPI.test(props.chatbotId, {
      event,
      text: reply,
      state: event === 'start' ? null : state.value,
      flow: props.getFlow(),
    });
    show(data);
  } catch (failure) {
    const body = failure?.response?.data || {};
    if (body.problems) emit('problems', body.problems);
    error.value = body.message || t('CRM_CHATBOTS.ERROR');
  } finally {
    isBusy.value = false;
    scrollDown();
  }
};

const start = () => {
  entries.value = [];
  state.value = null;
  phase.value = null;
  lastOptions.value = [];
  hasStarted.value = true;
  call('start');
};

const send = (value = text.value) => {
  const reply = String(value || '').trim();
  if (!reply || isBusy.value || !isWaiting.value) return;
  entries.value.push({ kind: 'customer', text: reply });
  text.value = '';
  lastOptions.value = [];
  call('reply', reply.slice(0, LIMITS.TEST_TEXT_MAX));
};

const skip = () => {
  entries.value.push({
    kind: 'note',
    text:
      phase.value === 'paused'
        ? t('CRM_CHATBOTS.TEST.SKIPPED_WAIT')
        : t('CRM_CHATBOTS.TEST.SKIPPED_ANSWER'),
  });
  call('wake');
};

defineExpose({ start });
</script>

<template>
  <section
    class="flex flex-col h-full min-h-[24rem] border rounded-xl border-n-weak bg-n-solid-1"
    data-test="test-chat"
  >
    <header class="flex items-center gap-2 px-3 py-2 border-b border-n-weak">
      <h2 class="flex-1 mb-0 text-sm font-medium text-n-slate-12">
        {{ t('CRM_CHATBOTS.TEST.TITLE') }}
      </h2>
      <Button
        :label="
          hasStarted
            ? t('CRM_CHATBOTS.TEST.RESTART')
            : t('CRM_CHATBOTS.TEST.START')
        "
        icon="i-lucide-rotate-ccw"
        size="xs"
        color="slate"
        variant="faded"
        type="button"
        :disabled="isBusy"
        data-test="test-start"
        @click="start"
      />
    </header>
    <p class="px-3 pt-2 mb-0 text-xs text-n-slate-11">
      {{ t('CRM_CHATBOTS.TEST.NOTHING_SENT') }}
    </p>
    <ol
      ref="list"
      class="flex flex-col flex-1 gap-2 p-3 m-0 overflow-y-auto list-none"
      aria-live="polite"
    >
      <li
        v-for="(entry, index) in entries"
        :key="index"
        class="max-w-[85%] text-sm break-words whitespace-pre-wrap"
        :class="{
          'self-start px-3 py-2 rounded-xl bg-n-alpha-2 text-n-slate-12':
            entry.kind === 'bot',
          'self-end px-3 py-2 rounded-xl bg-n-blue-9 text-white':
            entry.kind === 'customer',
          'self-center text-xs text-n-slate-11': entry.kind === 'note',
          'self-center text-xs font-medium text-n-teal-11':
            entry.kind === 'outcome',
        }"
        :data-test="`test-${entry.kind}`"
      >
        <span
          v-if="entry.media"
          class="flex items-center gap-1.5 font-medium"
          :class="{ 'mb-1': entry.text }"
          data-test="test-media"
        >
          <Icon
            :icon="MEDIA_ICONS[entry.media.file_type] || MEDIA_ICONS.file"
            class="flex-shrink-0 size-4"
          />
          <span class="min-w-0 break-all">{{ entry.media.name }}</span>
        </span>
        <span v-if="entry.text">{{ entry.text }}</span>
      </li>
      <li v-if="lastOptions.length" class="flex flex-wrap gap-1">
        <Button
          v-for="option in lastOptions"
          :key="option"
          :label="option"
          size="xs"
          color="blue"
          variant="faded"
          type="button"
          :disabled="isBusy"
          data-test="test-option"
          @click="send(option)"
        />
      </li>
    </ol>
    <p
      v-if="error"
      role="alert"
      class="px-3 mb-2 text-xs text-n-ruby-11"
      data-test="test-error"
    >
      {{ error }}
    </p>
    <footer
      v-if="isWaiting"
      class="flex flex-col gap-2 p-3 border-t border-n-weak"
    >
      <form class="flex items-center gap-2" @submit.prevent="send()">
        <Input
          v-model="text"
          :placeholder="t('CRM_CHATBOTS.TEST.PLACEHOLDER')"
          :maxlength="LIMITS.TEST_TEXT_MAX"
          :disabled="isBusy"
          class="flex-1"
          data-test="test-input"
        />
        <Button
          icon="i-lucide-send-horizontal"
          size="sm"
          type="submit"
          :disabled="isBusy || !text.trim()"
          :aria-label="t('CRM_CHATBOTS.TEST.SEND')"
          :title="t('CRM_CHATBOTS.TEST.SEND')"
          data-test="test-send"
        />
      </form>
      <Button
        :label="
          phase === 'paused'
            ? t('CRM_CHATBOTS.TEST.SKIP_WAIT')
            : t('CRM_CHATBOTS.TEST.NO_ANSWER')
        "
        icon="i-lucide-fast-forward"
        size="xs"
        color="slate"
        variant="ghost"
        type="button"
        class="self-start"
        :disabled="isBusy"
        data-test="test-skip"
        @click="skip"
      />
    </footer>
  </section>
</template>

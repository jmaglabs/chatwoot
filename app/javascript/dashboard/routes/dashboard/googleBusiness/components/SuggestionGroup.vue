<script setup>
// Several suggestions of the AI at once: approve (after a yes) or refuse.
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';

const props = defineProps({
  // useSuggestionQueue
  queue: { type: Object, required: true },
});

const { t } = useI18n();

const dialog = ref(null);
// What the person was looking at when they asked.
const asked = ref([]);

const count = computed(() => props.queue.chosen.value.length);
const progress = computed(() => props.queue.progress.value);
const result = computed(() => props.queue.result.value);

const progressText = computed(() => {
  const { kind, done, total } = progress.value;
  const values = { current: Math.min(done + 1, total), total };
  return kind === 'approve'
    ? t('GOOGLE_BUSINESS.REVIEWS.GROUP.PUBLISHING', values)
    : t('GOOGLE_BUSINESS.REVIEWS.GROUP.REFUSING', values);
});
const resultText = computed(() => {
  const { kind, succeeded, total } = result.value;
  const values = { count: succeeded, total };
  return kind === 'approve'
    ? t('GOOGLE_BUSINESS.REVIEWS.GROUP.PUBLISHED', values)
    : t('GOOGLE_BUSINESS.REVIEWS.GROUP.REFUSED', values);
});

const askToApprove = () => {
  asked.value = props.queue.snapshot();
  dialog.value?.open();
};
const approve = () => {
  dialog.value?.close();
  props.queue.run('approve', asked.value);
};
const refuse = () => props.queue.run('refuse', props.queue.snapshot());
</script>

<template>
  <div class="flex flex-col min-w-0 gap-3">
    <div
      v-if="progress"
      role="status"
      class="flex flex-wrap items-center justify-between gap-3 px-4 py-3 rounded-xl bg-n-alpha-1"
      data-testid="google-group-progress"
    >
      <span class="min-w-0 text-sm break-words text-n-slate-12">
        {{ progressText }}
      </span>
      <Button
        type="button"
        size="sm"
        variant="faded"
        color="slate"
        :label="t('GOOGLE_BUSINESS.REVIEWS.GROUP.STOP')"
        data-testid="google-group-stop"
        @click="queue.stop()"
      />
    </div>
    <div
      v-else-if="queue.choices.value.length"
      class="flex flex-wrap items-center gap-x-4 gap-y-2"
      data-testid="google-group"
    >
      <label
        class="flex items-center min-w-0 gap-2 mb-0 text-sm cursor-pointer text-n-slate-12"
      >
        <Checkbox
          class="shrink-0"
          :model-value="queue.isAllChosen.value"
          :indeterminate="count > 0 && !queue.isAllChosen.value"
          data-testid="google-group-all"
          @update:model-value="queue.chooseAll"
        />
        <span class="min-w-0 break-words">
          {{
            count
              ? t('GOOGLE_BUSINESS.REVIEWS.GROUP.CHOSEN', { count }, count)
              : t('GOOGLE_BUSINESS.REVIEWS.GROUP.CHOOSE_ALL')
          }}
        </span>
      </label>
      <div v-if="count" class="flex flex-wrap gap-2">
        <Button
          type="button"
          size="sm"
          :label="t('GOOGLE_BUSINESS.REVIEWS.GROUP.APPROVE')"
          data-testid="google-group-approve"
          @click="askToApprove"
        />
        <Button
          type="button"
          size="sm"
          variant="faded"
          color="slate"
          :label="t('GOOGLE_BUSINESS.REVIEWS.GROUP.REFUSE')"
          data-testid="google-group-refuse"
          @click="refuse"
        />
      </div>
    </div>

    <div
      v-if="result"
      role="status"
      class="flex items-start justify-between gap-2 px-4 py-3 text-sm rounded-xl"
      :class="
        result.succeeded === result.total
          ? 'bg-n-teal-3 text-n-teal-12'
          : 'bg-n-amber-3 text-n-amber-12'
      "
      data-testid="google-group-result"
    >
      <div class="flex flex-col min-w-0 gap-1">
        <span class="font-medium break-words">{{ resultText }}</span>
        <span
          v-for="failure in result.failures"
          :key="failure.message"
          class="break-words"
        >
          {{ t('GOOGLE_BUSINESS.REVIEWS.GROUP.FAILURE', failure) }}
        </span>
        <span v-if="result.left" class="break-words">
          {{
            t(
              'GOOGLE_BUSINESS.REVIEWS.GROUP.LEFT',
              { count: result.left },
              result.left
            )
          }}
        </span>
      </div>
      <Button
        type="button"
        size="xs"
        variant="ghost"
        color="slate"
        icon="i-lucide-x"
        class="shrink-0"
        :aria-label="t('GOOGLE_BUSINESS.REVIEWS.GROUP.DISMISS')"
        data-testid="google-group-dismiss"
        @click="queue.dismiss()"
      />
    </div>

    <Dialog
      ref="dialog"
      :title="
        t(
          'GOOGLE_BUSINESS.REVIEWS.GROUP.CONFIRM_TITLE',
          { count: asked.length },
          asked.length
        )
      "
      :description="t('GOOGLE_BUSINESS.REVIEWS.GROUP.CONFIRM_DESCRIPTION')"
      :confirm-button-label="t('GOOGLE_BUSINESS.REVIEWS.GROUP.CONFIRM')"
      @confirm="approve"
    />
  </div>
</template>

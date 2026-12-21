<script setup>
import { computed, nextTick, onBeforeUnmount, ref, shallowRef } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useNumberFormatter } from 'shared/composables/useNumberFormatter';
import { useBulkOperation } from 'dashboard/composables/listing/useBulkOperation';

import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';

// Takes one action over many rows from the confirmation to the result:
// start({ action, ids | filters, labels, values, valueName, name }). `values` go to the
// server as they are and `valueName` is what the person reads.
const props = defineProps({
  type: { type: String, required: true }, // Contact or Company
});

const emit = defineEmits(['accepted', 'finished']);

// Above this, or for "everything in the filter", the person types the quantity.
const TYPE_COUNT_ABOVE = 20;
// Quick actions end before this and never open the window.
const QUIET_TIME = 1500;

const { t, te } = useI18n();
const { formatFullNumber } = useNumberFormatter();
const { selection, operation, progress, prepare, run, reset } =
  useBulkOperation();

const dialogRef = ref(null);
const phase = ref('idle'); // idle, preparing, confirm, progress, result
const request = shallowRef({});
const typedCount = ref('');
const isSending = ref(false);
let isOpen = false;
let quietTimer = null;

const isBusy = computed(
  () => ['preparing', 'progress'].includes(phase.value) || isSending.value
);
const isDelete = computed(() => request.value.action === 'delete');
const count = computed(() => selection.value?.count || 0);

const actionKey = computed(
  () =>
    `LISTING.OPERATION.${props.type.toUpperCase()}.${(request.value.action || 'delete').toUpperCase()}`
);
const text = (key, n) =>
  t(`${actionKey.value}.${key}`, { count: formatFullNumber(n) }, n);

const title = computed(() => {
  if (phase.value === 'preparing') return '';
  if (phase.value === 'progress') return t(`${actionKey.value}.WORKING`);
  if (phase.value === 'result') return text('DONE', operation.value.succeeded);
  if (request.value.name && count.value === 1) {
    return t(`${actionKey.value}.TITLE_ONE`, { name: request.value.name });
  }
  return text('TITLE', count.value);
});

// What is lost (or kept) along with the items, from the server's own count.
const details = computed(() => {
  if (!isDelete.value) {
    const labels = (request.value.labels || []).join(', ');
    const { valueName } = request.value;
    return [t(`${actionKey.value}.DETAIL`, { labels, value: valueName })];
  }
  const related =
    selection.value?.conversationsCount ?? selection.value?.contactsCount ?? 0;
  return [
    related ? text('LOSS', related) : t(`${actionKey.value}.LOSS_NONE`),
    ...(te(`${actionKey.value}.ONLINE`)
      ? [t(`${actionKey.value}.ONLINE`)]
      : []),
  ];
});

const mustTypeCount = computed(
  () =>
    isDelete.value &&
    (count.value > TYPE_COUNT_ABOVE || Boolean(request.value.filters))
);
const isCountRight = computed(
  () => Number(String(typedCount.value).replace(/[\s.,]/g, '')) === count.value
);
const canConfirm = computed(() => !mustTypeCount.value || isCountRight.value);

const failureCounts = computed(() =>
  Object.entries(operation.value?.failureCounts || {}).filter(([, n]) => n > 0)
);
const reasonText = (reason, n) =>
  t(
    `LISTING.OPERATION.REASON.${reason.replace(/([A-Z])/g, '_$1').toUpperCase()}`,
    { count: formatFullNumber(n) },
    n
  );
const failed = computed(() =>
  failureCounts.value.reduce((sum, [, n]) => sum + n, 0)
);
const namedFailures = computed(() =>
  (operation.value?.failures || []).filter(({ name }) => name)
);
const unnamedFailures = computed(
  () => failed.value - namedFailures.value.length
);

const openDialog = () => {
  if (isOpen) return;
  isOpen = true;
  dialogRef.value?.open();
};
const closeDialog = () => {
  if (isOpen) dialogRef.value?.close();
};

const ERRORS = {
  401: 'FORBIDDEN',
  403: 'FORBIDDEN',
  409: 'EXPORT_BUSY',
};
const showError = error => {
  const code = String(error?.response?.data?.error || '').toUpperCase();
  const key = te(`LISTING.OPERATION.ERRORS.${code}`)
    ? code
    : ERRORS[error?.response?.status] || 'UNKNOWN';
  useAlert(t(`LISTING.OPERATION.ERRORS.${key}`));
};

const finish = () => {
  clearTimeout(quietTimer);
  emit('finished', operation.value);
  if (failed.value) {
    phase.value = 'result';
    openDialog();
    return;
  }
  useAlert(text('DONE', operation.value.succeeded));
  phase.value = 'idle';
  closeDialog();
};

// The action was accepted, but nobody can say how it ended: the list shows what changed.
const lose = () => {
  clearTimeout(quietTimer);
  emit('finished', operation.value);
  phase.value = 'idle';
  closeDialog();
  useAlert(t('LISTING.OPERATION.ERRORS.RESULT_LOST'));
};

const giveUp = error => {
  phase.value = 'idle';
  closeDialog();
  showError(error);
};

const send = async () => {
  isSending.value = true;
  try {
    const started = await run({
      action: request.value.action,
      labels: request.value.labels,
      values: request.value.values,
      confirmCount: isDelete.value ? count.value : undefined,
      onFinish: finish,
      onLost: lose,
    });
    emit('accepted');
    if (!started) {
      // An export goes to the exports page instead of answering here.
      phase.value = 'idle';
      useAlert(text('DONE', count.value), {
        type: 'link',
        to: {
          name: 'settings_data_imports',
          query: { tab: 'export' },
        },
        message: t(`${actionKey.value}.LINK`),
      });
    } else if (!started.finished) {
      phase.value = 'progress';
      if (!isOpen) quietTimer = setTimeout(openDialog, QUIET_TIME);
    }
  } catch (error) {
    giveUp(error);
  } finally {
    isSending.value = false;
  }
};

const start = async options => {
  if (isBusy.value) return;
  clearTimeout(quietTimer);
  reset();
  request.value = options;
  typedCount.value = '';
  phase.value = 'preparing';

  const mustConfirm =
    ['delete', 'block', 'unblock', 'ai_block', 'ai_unblock'].includes(
      options.action
    ) ||
    (options.filters && options.action !== 'export');
  if (mustConfirm) openDialog();

  let prepared;
  try {
    prepared = await prepare({
      type: props.type,
      ids: options.ids,
      filters: options.filters,
    });
  } catch (error) {
    if (request.value === options) giveUp(error);
    return;
  }
  // Replaced by another action, or closed while the items were being counted.
  if (!prepared || (mustConfirm && !isOpen)) return;
  if (!count.value) {
    giveUp({ response: { data: { error: 'empty_selection' } } });
    return;
  }
  if (mustConfirm) {
    phase.value = 'confirm';
    await nextTick();
  } else {
    await send();
  }
};

const onConfirm = () => {
  if (phase.value !== 'confirm' || !canConfirm.value || isSending.value) return;
  send();
};

const onClose = () => {
  isOpen = false;
  if (phase.value !== 'progress') phase.value = 'idle';
};

onBeforeUnmount(() => clearTimeout(quietTimer));

defineExpose({ start, isBusy });
</script>

<template>
  <Dialog
    ref="dialogRef"
    :type="isDelete ? 'alert' : 'edit'"
    :title="title"
    overflow-y-auto
    @confirm="onConfirm"
    @close="onClose"
  >
    <div
      v-if="phase === 'preparing'"
      class="flex items-center gap-3 text-sm text-n-slate-11"
      role="status"
    >
      <Spinner />
      {{ t('LISTING.OPERATION.PREPARING') }}
    </div>

    <div v-else-if="phase === 'confirm'" class="flex flex-col gap-3 text-sm">
      <p
        v-for="line in details"
        :key="line"
        class="mb-0 break-words text-n-slate-11"
      >
        {{ line }}
      </p>
      <p v-if="request.filters" class="mb-0 text-n-slate-11">
        {{ t('LISTING.OPERATION.FROZEN') }}
      </p>
      <p v-if="isDelete" class="mb-0 font-medium text-n-ruby-11">
        {{ t('LISTING.OPERATION.CANNOT_UNDO') }}
      </p>
      <Input
        v-if="mustTypeCount"
        v-model="typedCount"
        autofocus
        inputmode="numeric"
        autocomplete="off"
        :label="
          t('LISTING.OPERATION.TYPE_COUNT', { count: formatFullNumber(count) })
        "
      />
    </div>

    <div v-else-if="phase === 'progress'" class="flex flex-col gap-3 text-sm">
      <div
        role="progressbar"
        :aria-valuenow="progress"
        aria-valuemin="0"
        aria-valuemax="100"
        :aria-label="title"
        class="w-full h-2 overflow-hidden rounded-full bg-n-alpha-2"
      >
        <div
          class="h-full transition-[width] duration-300 rounded-full bg-n-brand"
          :style="{ width: `${progress}%` }"
        />
      </div>
      <p class="mb-0 tabular-nums text-n-slate-12" aria-live="polite">
        {{
          t('LISTING.OPERATION.PROGRESS', {
            processed: formatFullNumber(operation?.processed || 0),
            total: formatFullNumber(operation?.total || 0),
          })
        }}
      </p>
      <p class="mb-0 text-n-slate-11">
        {{ t('LISTING.OPERATION.PROGRESS_HINT') }}
      </p>
    </div>

    <div v-else-if="phase === 'result'" class="flex flex-col gap-3 text-sm">
      <p class="mb-0 font-medium text-n-slate-12">
        {{
          t(
            'LISTING.OPERATION.NOT_DONE',
            { count: formatFullNumber(failed) },
            failed
          )
        }}
      </p>
      <ul class="flex flex-col gap-1 m-0 list-disc ps-5 text-n-slate-11">
        <li v-for="[reason, n] in failureCounts" :key="reason">
          {{ reasonText(reason, n) }}
        </li>
      </ul>
      <ul
        v-if="namedFailures.length"
        class="flex flex-col gap-1 p-3 m-0 overflow-y-auto list-none rounded-lg max-h-40 bg-n-alpha-2 text-n-slate-12"
      >
        <li
          v-for="failure in namedFailures"
          :key="failure.id"
          class="break-words"
        >
          {{ failure.name }}
        </li>
        <li v-if="unnamedFailures > 0" class="text-n-slate-11">
          {{
            t(
              'LISTING.OPERATION.MORE_FAILURES',
              { count: formatFullNumber(unnamedFailures) },
              unnamedFailures
            )
          }}
        </li>
      </ul>
    </div>

    <template #footer>
      <div class="flex items-center justify-between w-full gap-3">
        <Button
          variant="faded"
          color="slate"
          type="button"
          class="w-full"
          :label="
            phase === 'confirm' || phase === 'preparing'
              ? t('DIALOG.BUTTONS.CANCEL')
              : t('LISTING.OPERATION.CLOSE')
          "
          @click="closeDialog"
        />
        <Button
          v-if="phase === 'confirm'"
          type="submit"
          class="w-full"
          :color="isDelete ? 'ruby' : 'blue'"
          :label="t(`${actionKey}.CONFIRM`)"
          :is-loading="isSending"
          :disabled="!canConfirm || isSending"
        />
      </div>
    </template>
  </Dialog>
</template>

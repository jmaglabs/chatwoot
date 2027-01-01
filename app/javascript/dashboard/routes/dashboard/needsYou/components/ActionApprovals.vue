<script setup>
// The actions the AI agents wait for someone to allow. The customer already
// confirmed; approving runs the action once, right away.
import { onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import CrmAiActionApprovalsAPI from 'dashboard/api/crmAiActionApprovals';
import Button from 'dashboard/components-next/button/Button.vue';

const emit = defineEmits(['count', 'failed']);

const { t, locale } = useI18n();
const { accountScopedRoute } = useAccount();

const rows = ref([]);
const total = ref(0);
const hasError = ref(false);
// { id, action } being decided.
const busy = ref(null);

const report = () => emit('count', total.value, false);
const load = async () => {
  hasError.value = false;
  try {
    const { data } = await CrmAiActionApprovalsAPI.get();
    rows.value = data.payload || [];
    total.value = data.meta?.count ?? rows.value.length;
    report();
  } catch {
    hasError.value = true;
    emit('failed');
  }
};
onMounted(load);

const when = iso =>
  new Date(iso).toLocaleString(locale.value.replace('_', '-'), {
    dateStyle: 'short',
    timeStyle: 'short',
  });
const valueText = value =>
  typeof value === 'object' ? JSON.stringify(value) : String(value);
const valuesOf = row => Object.entries(row.arguments || {});

const outcome = data => {
  if (data.status === 'refused') return t('NEEDS_YOU.APPROVALS.REFUSED');
  if (data.status === 'failed') return t('NEEDS_YOU.APPROVALS.FAILED');
  return t('NEEDS_YOU.APPROVALS.DONE');
};

const decide = async (row, action) => {
  busy.value = { id: row.id, action };
  try {
    const { data } = await CrmAiActionApprovalsAPI[action](row.id);
    useAlert(outcome(data.payload));
    rows.value = rows.value.filter(item => item.id !== row.id);
    total.value = Math.max(total.value - 1, rows.value.length);
    report();
  } catch (error) {
    useAlert(error.response?.data?.message || t('NEEDS_YOU.APPROVALS.ERROR'));
    // Someone else may have decided it, or it expired.
    await load();
  } finally {
    busy.value = null;
  }
};
const isBusy = (row, action) =>
  busy.value?.id === row.id && busy.value.action === action;
</script>

<template>
  <p v-if="hasError" role="alert" class="m-0 text-sm text-n-ruby-11">
    {{ t('NEEDS_YOU.LOAD_ERROR') }}
  </p>
  <ul v-else class="flex flex-col gap-2 p-0 m-0 list-none">
    <li
      v-for="row in rows"
      :key="row.id"
      class="flex flex-col min-w-0 gap-2 p-3 rounded-lg outline outline-1 outline-n-weak bg-n-solid-1"
      data-testid="needs-you-approval"
    >
      <div class="flex flex-wrap items-center text-xs gap-x-2 gap-y-1">
        <span class="min-w-0 text-sm font-medium break-words text-n-slate-12">
          {{ row.label }}
        </span>
        <span
          v-if="row.agent_name"
          class="min-w-0 [overflow-wrap:anywhere] text-n-slate-11"
        >
          {{ t('NEEDS_YOU.APPROVALS.BY', { name: row.agent_name }) }}
        </span>
        <span class="text-n-slate-11 ms-auto">
          {{ t('NEEDS_YOU.APPROVALS.UNTIL', { date: when(row.expires_at) }) }}
        </span>
      </div>
      <dl v-if="valuesOf(row).length" class="flex flex-col gap-1 m-0 text-sm">
        <div
          v-for="[name, value] in valuesOf(row)"
          :key="name"
          class="flex flex-wrap min-w-0 gap-x-1.5"
        >
          <dt class="text-n-slate-11 break-all">{{ `${name}:` }}</dt>
          <dd class="min-w-0 m-0 text-n-slate-12 [overflow-wrap:anywhere]">
            {{ valueText(value) }}
          </dd>
        </div>
      </dl>
      <div class="flex flex-wrap items-center gap-2">
        <Button
          size="sm"
          icon="i-lucide-check"
          :label="t('NEEDS_YOU.APPROVALS.APPROVE')"
          :is-loading="isBusy(row, 'approve')"
          :disabled="Boolean(busy)"
          data-testid="needs-you-approve"
          @click="decide(row, 'approve')"
        />
        <Button
          size="sm"
          variant="faded"
          color="slate"
          icon="i-lucide-x"
          :label="t('NEEDS_YOU.APPROVALS.REJECT')"
          :is-loading="isBusy(row, 'reject')"
          :disabled="Boolean(busy)"
          data-testid="needs-you-reject"
          @click="decide(row, 'reject')"
        />
        <RouterLink
          :to="
            accountScopedRoute('inbox_conversation', {
              conversation_id: row.conversation_display_id,
            })
          "
          class="text-sm text-n-blue-11 hover:underline"
        >
          {{
            t('NEEDS_YOU.OPEN_CONVERSATION', {
              id: row.conversation_display_id,
            })
          }}
        </RouterLink>
      </div>
    </li>
  </ul>
</template>

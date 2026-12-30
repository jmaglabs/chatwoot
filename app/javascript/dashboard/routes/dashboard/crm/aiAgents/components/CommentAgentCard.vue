<script setup>
// The comment agent in the list of agents: one per account, so it is a card of
// its own and cannot be deleted.
import { onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import CrmCommentAgentAPI from 'dashboard/api/crmCommentAgent';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import { ROUTES, apiErrorMessage } from '../helpers';

const { t } = useI18n();
const router = useRouter();
const { accountScopedRoute } = useAccount();

const agent = ref(null);
const isBusy = ref(false);

const load = async () => {
  try {
    const { data } = await CrmCommentAgentAPI.show();
    agent.value = data.payload;
  } catch {
    // The list of agents stays usable without the card.
    agent.value = null;
  }
};

const toggle = async enabled => {
  isBusy.value = true;
  try {
    const { data } = await CrmCommentAgentAPI.save({ enabled });
    agent.value = data.payload;
    useAlert(
      enabled
        ? t('CRM_AI_AGENTS.STATUS.TURNED_ON')
        : t('CRM_AI_AGENTS.STATUS.TURNED_OFF')
    );
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_AI_AGENTS.GENERIC_ERROR')));
  } finally {
    isBusy.value = false;
  }
};

const openPage = () => router.push(accountScopedRoute(ROUTES.COMMENT_AGENT));

onMounted(load);
</script>

<!-- eslint-disable-next-line vue/no-root-v-if -->
<template>
  <section
    v-if="agent"
    data-testid="comment-agent-card"
    class="flex flex-wrap items-center gap-3 px-4 py-3 border rounded-xl border-n-weak"
  >
    <Switch
      data-testid="comment-agent-enabled"
      :model-value="agent.enabled"
      :disabled="isBusy"
      :aria-label="
        t('CRM_AI_AGENTS.STATUS.SWITCH', {
          name: t('CRM_AI_AGENTS.COMMENTS.NAME'),
        })
      "
      @update:model-value="toggle"
    />
    <button
      type="button"
      data-testid="comment-agent-open"
      class="flex flex-col flex-1 min-w-0 gap-1 text-start"
      @click="openPage"
    >
      <span class="flex flex-wrap items-center gap-2">
        <span class="min-w-0 text-sm font-medium break-words text-n-slate-12">
          {{ t('CRM_AI_AGENTS.COMMENTS.NAME') }}
        </span>
        <span
          v-if="!agent.enabled"
          data-testid="comment-agent-off"
          class="px-2 py-0.5 text-xs rounded-full bg-n-slate-3 text-n-slate-11"
        >
          {{ t('CRM_AI_AGENTS.STATUS.OFF') }}
        </span>
      </span>
      <span class="text-xs break-words text-n-slate-11">
        {{ t('CRM_AI_AGENTS.COMMENTS.SUMMARY') }}
      </span>
    </button>
    <span
      class="i-lucide-chevron-right size-4 shrink-0 text-n-slate-10 rtl:rotate-180"
      aria-hidden="true"
    />
  </section>
</template>

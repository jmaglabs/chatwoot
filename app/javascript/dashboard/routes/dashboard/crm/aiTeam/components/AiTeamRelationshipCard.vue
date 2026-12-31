<script setup>
// The Relacionamento on the agents of the Equipe de IA: it writes the replies
// of "Responder todos com IA" in the comments. One per account, with its own
// settings and page (it has no autonomy to choose).
import { onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import CrmCommentAgentAPI from 'dashboard/api/crmCommentAgent';
import Button from 'dashboard/components-next/button/Button.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import { ROUTES, apiError } from '../helpers';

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
    // The other agents stay usable without the card.
    agent.value = null;
  }
};

// The switch saves at once.
const toggle = async enabled => {
  isBusy.value = true;
  try {
    const { data } = await CrmCommentAgentAPI.save({ enabled });
    agent.value = data.payload;
    useAlert(t('CRM_AI_TEAM.SETTINGS.SAVED'));
  } catch (error) {
    useAlert(apiError(error, t('CRM_AI_TEAM.GENERIC_ERROR')));
  } finally {
    isBusy.value = false;
  }
};

const openPage = () => router.push(accountScopedRoute(ROUTES.RELATIONSHIP));

onMounted(load);
</script>

<!-- eslint-disable-next-line vue/no-root-v-if -->
<template>
  <li
    v-if="agent"
    class="flex flex-col min-w-0 gap-3 p-4 rounded-xl outline outline-1 outline-n-weak bg-n-solid-1"
    data-testid="comment-agent-card"
  >
    <div class="flex items-start justify-between min-w-0 gap-3">
      <div class="flex flex-col min-w-0 gap-1">
        <h3 class="m-0 text-sm font-medium break-words text-n-slate-12">
          {{ t('CRM_AI_AGENTS.COMMENTS.NAME') }}
        </h3>
        <p class="m-0 text-sm break-words text-n-slate-11">
          {{ t('CRM_AI_AGENTS.COMMENTS.SUMMARY') }}
        </p>
      </div>
      <Switch
        data-testid="comment-agent-enabled"
        class="mt-0.5"
        :model-value="agent.enabled"
        :disabled="isBusy"
        :aria-label="
          t('CRM_AI_TEAM.SETTINGS.SWITCH', {
            name: t('CRM_AI_AGENTS.COMMENTS.NAME'),
          })
        "
        @update:model-value="toggle"
      />
    </div>
    <ul class="flex flex-wrap min-w-0 gap-2 p-0 m-0 list-none">
      <li
        class="px-2 py-0.5 text-xs break-words rounded-md bg-n-alpha-2 text-n-slate-12"
      >
        {{ t('CRM_AI_AGENTS.COMMENTS.WHEN') }}
      </li>
      <li
        class="px-2 py-0.5 text-xs break-words rounded-md bg-n-alpha-2 text-n-slate-11"
        data-testid="comment-agent-instructions-summary"
      >
        {{
          agent.instructions
            ? t('CRM_AI_TEAM.SETTINGS.SUMMARY.CUSTOM')
            : t('CRM_AI_TEAM.SETTINGS.SUMMARY.NO_CUSTOM')
        }}
      </li>
    </ul>
    <div class="flex flex-wrap min-w-0 gap-2">
      <Button
        size="sm"
        variant="faded"
        color="slate"
        type="button"
        class="max-w-full"
        icon="i-lucide-sliders-horizontal"
        data-testid="comment-agent-open"
        :label="t('CRM_AI_TEAM.SETTINGS.DETAILS_EDIT')"
        @click="openPage"
      />
    </div>
  </li>
</template>

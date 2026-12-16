<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useMapGetter, useStore } from 'dashboard/composables/store';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import AgentBotModal from '../../../settings/agentBots/components/AgentBotModal.vue';

// External bots (Agent Bots that answer by webhook), shown with the AI
// agents so the account has a single place for automated answers.
const { t } = useI18n();
const store = useStore();

const bots = useMapGetter('agentBots/getBots');
const uiFlags = useMapGetter('agentBots/getUIFlags');

const modalType = ref('create');
const selectedBot = ref({});
const modalRef = ref(null);
const deleteDialogRef = ref(null);

const ownBots = computed(() => bots.value || []);

const openCreate = () => {
  modalType.value = 'create';
  selectedBot.value = {};
  modalRef.value.dialogRef.open();
};

const openEdit = bot => {
  modalType.value = 'edit';
  selectedBot.value = bot;
  modalRef.value.dialogRef.open();
};

const openDelete = bot => {
  selectedBot.value = bot;
  deleteDialogRef.value.open();
};

const confirmDelete = async () => {
  try {
    await store.dispatch('agentBots/delete', selectedBot.value.id);
    useAlert(t('AGENT_BOTS.DELETE.API.SUCCESS_MESSAGE'));
  } catch (error) {
    useAlert(t('AGENT_BOTS.DELETE.API.ERROR_MESSAGE'));
  } finally {
    deleteDialogRef.value.close();
    selectedBot.value = {};
  }
};

onMounted(() => store.dispatch('agentBots/get'));
</script>

<template>
  <section class="flex flex-col gap-3" data-testid="ai-webhook-bots">
    <div class="flex flex-wrap items-start justify-between gap-3">
      <div class="flex flex-col flex-1 min-w-0 gap-1">
        <h2 class="mb-0 text-base font-medium text-n-slate-12">
          {{ t('CRM_AI_AGENTS.WEBHOOKS.TITLE') }}
        </h2>
        <p class="mb-0 text-sm text-n-slate-11">
          {{ t('CRM_AI_AGENTS.WEBHOOKS.DESCRIPTION') }}
        </p>
      </div>
      <Button
        data-testid="ai-webhook-add"
        :label="t('CRM_AI_AGENTS.WEBHOOKS.ADD')"
        icon="i-lucide-webhook"
        variant="faded"
        size="sm"
        type="button"
        @click="openCreate"
      />
    </div>
    <p
      v-if="!ownBots.length"
      data-testid="ai-webhook-empty"
      class="mb-0 text-sm text-n-slate-11"
    >
      {{ t('CRM_AI_AGENTS.WEBHOOKS.EMPTY') }}
    </p>
    <ul
      v-else
      class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
    >
      <li
        v-for="bot in ownBots"
        :key="bot.id"
        data-testid="ai-webhook-row"
        class="flex flex-wrap items-center gap-3 px-4 py-3"
      >
        <div class="flex flex-col flex-1 min-w-0 gap-1">
          <span class="flex items-center gap-2">
            <span class="text-sm font-medium truncate text-n-slate-12">
              {{ bot.name }}
            </span>
            <span
              class="px-2 py-0.5 text-xs rounded-full bg-n-blue-3 text-n-blue-11"
            >
              {{ t('CRM_AI_AGENTS.WEBHOOKS.BADGE') }}
            </span>
          </span>
          <span class="text-xs truncate text-n-slate-11">
            {{ bot.outgoing_url || bot.bot_config?.webhook_url }}
          </span>
        </div>
        <template v-if="!bot.system_bot">
          <Button
            data-testid="ai-webhook-edit"
            :aria-label="t('CRM_AI_AGENTS.WEBHOOKS.EDIT')"
            icon="i-lucide-pencil"
            variant="ghost"
            color="slate"
            size="sm"
            type="button"
            @click="openEdit(bot)"
          />
          <Button
            data-testid="ai-webhook-delete"
            :aria-label="t('CRM_AI_AGENTS.WEBHOOKS.DELETE')"
            icon="i-lucide-trash-2"
            variant="ghost"
            color="slate"
            size="sm"
            type="button"
            @click="openDelete(bot)"
          />
        </template>
      </li>
    </ul>

    <AgentBotModal
      ref="modalRef"
      :type="modalType"
      :selected-bot="selectedBot"
    />
    <Dialog
      ref="deleteDialogRef"
      type="alert"
      :title="t('AGENT_BOTS.DELETE.CONFIRM.TITLE')"
      :description="
        t('AGENT_BOTS.DELETE.CONFIRM.MESSAGE', { name: selectedBot.name || '' })
      "
      :is-loading="uiFlags.isDeleting"
      :confirm-button-label="t('AGENT_BOTS.DELETE.CONFIRM.YES')"
      :cancel-button-label="t('AGENT_BOTS.DELETE.CONFIRM.NO')"
      @confirm="confirmDelete"
    />
  </section>
</template>

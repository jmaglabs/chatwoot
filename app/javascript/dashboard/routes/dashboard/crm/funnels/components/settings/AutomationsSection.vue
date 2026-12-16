<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CrmFunnelsAPI from 'dashboard/api/crmFunnels';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import { apiErrorMessage } from '../../composables/useFunnelBoard';
import { AUTOMATION_FLAGS } from '../../helpers/constants';

// The five automations of the funnel. Each switch saves right away.
const props = defineProps({
  funnel: { type: Object, required: true },
});

const emit = defineEmits(['updated']);

const { t } = useI18n();
const savingFlag = ref(null);

const automationTexts = () => ({
  auto_create_tasks: {
    label: t('CRM_FUNNELS.SETTINGS.AUTOMATIONS.AUTO_CREATE_TASKS.LABEL'),
    hint: t('CRM_FUNNELS.SETTINGS.AUTOMATIONS.AUTO_CREATE_TASKS.HINT'),
  },
  auto_assign_task: {
    label: t('CRM_FUNNELS.SETTINGS.AUTOMATIONS.AUTO_ASSIGN_TASK.LABEL'),
    hint: t('CRM_FUNNELS.SETTINGS.AUTOMATIONS.AUTO_ASSIGN_TASK.HINT'),
  },
  auto_assign_conversation: {
    label: t('CRM_FUNNELS.SETTINGS.AUTOMATIONS.AUTO_ASSIGN_CONVERSATION.LABEL'),
    hint: t('CRM_FUNNELS.SETTINGS.AUTOMATIONS.AUTO_ASSIGN_CONVERSATION.HINT'),
  },
  resolve_conversation_on_task_done: {
    label: t(
      'CRM_FUNNELS.SETTINGS.AUTOMATIONS.RESOLVE_CONVERSATION_ON_TASK_DONE.LABEL'
    ),
    hint: t(
      'CRM_FUNNELS.SETTINGS.AUTOMATIONS.RESOLVE_CONVERSATION_ON_TASK_DONE.HINT'
    ),
  },
  win_task_on_conversation_resolved: {
    label: t(
      'CRM_FUNNELS.SETTINGS.AUTOMATIONS.WIN_TASK_ON_CONVERSATION_RESOLVED.LABEL'
    ),
    hint: t(
      'CRM_FUNNELS.SETTINGS.AUTOMATIONS.WIN_TASK_ON_CONVERSATION_RESOLVED.HINT'
    ),
  },
});

const automations = computed(() => {
  const texts = automationTexts();
  return AUTOMATION_FLAGS.map(flag => ({ flag, ...texts[flag] }));
});

const toggle = async (flag, value) => {
  savingFlag.value = flag;
  try {
    const { data } = await CrmFunnelsAPI.update(props.funnel.id, {
      [flag]: value,
    });
    emit('updated', data);
    useAlert(t('CRM_FUNNELS.SETTINGS.AUTOMATIONS.SAVED'));
  } catch (error) {
    // The switch shows the saved value again.
    useAlert(apiErrorMessage(error, t('CRM_FUNNELS.GENERIC_ERROR')));
  } finally {
    savingFlag.value = null;
  }
};
</script>

<template>
  <div class="flex flex-col gap-4">
    <p class="text-sm text-n-slate-11 mb-0">
      {{ t('CRM_FUNNELS.SETTINGS.AUTOMATIONS.DESCRIPTION') }}
    </p>
    <ul
      class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
    >
      <li
        v-for="item in automations"
        :key="item.flag"
        class="flex items-start gap-3 px-4 py-3"
      >
        <div class="flex flex-col flex-1 min-w-0 gap-0.5">
          <span
            :id="`crm-automation-${item.flag}`"
            class="text-sm font-medium text-n-slate-12"
          >
            {{ item.label }}
          </span>
          <span
            :id="`crm-automation-${item.flag}-hint`"
            class="text-sm text-n-slate-11"
          >
            {{ item.hint }}
          </span>
        </div>
        <Switch
          class="mt-1"
          :model-value="!!funnel[item.flag]"
          :disabled="savingFlag !== null"
          :aria-labelledby="`crm-automation-${item.flag}`"
          :aria-describedby="`crm-automation-${item.flag}-hint`"
          @update:model-value="value => toggle(item.flag, value)"
        />
      </li>
    </ul>
  </div>
</template>

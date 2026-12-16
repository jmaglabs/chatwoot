<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CrmFunnelsAPI from 'dashboard/api/crmFunnels';
import Button from 'dashboard/components-next/button/Button.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import { apiErrorMessage } from '../../composables/useFunnelBoard';
import {
  NO_VALUE,
  ROUTABLE_EVENTS,
  ROUTABLE_EVENTS_COMING_SOON,
} from '../../helpers/constants';
import { routesFormValues, routesPayload } from '../../helpers/stageMeaning';

// "Para onde o card vai": for each event, the stage the conversation cards
// move to. An empty choice (or "Não mover") leaves the card where it is.
const props = defineProps({
  funnel: { type: Object, required: true },
});

const emit = defineEmits(['updated']);

const { t } = useI18n();

const values = ref({});
const isSaving = ref(false);
const saveError = ref('');

const stages = computed(() => props.funnel.stages || []);

const reset = () => {
  values.value = routesFormValues(props.funnel.event_routes, stages.value);
  saveError.value = '';
};

watch(() => props.funnel.id, reset, { immediate: true });

const eventTexts = () => ({
  lead_received: {
    label: t('CRM_FUNNELS.SETTINGS.ROUTES.EVENTS.LEAD_RECEIVED.LABEL'),
    hint: t('CRM_FUNNELS.SETTINGS.ROUTES.EVENTS.LEAD_RECEIVED.HINT'),
  },
  customer_replied: {
    label: t('CRM_FUNNELS.SETTINGS.ROUTES.EVENTS.CUSTOMER_REPLIED.LABEL'),
    hint: t('CRM_FUNNELS.SETTINGS.ROUTES.EVENTS.CUSTOMER_REPLIED.HINT'),
  },
  conversation_resolved: {
    label: t('CRM_FUNNELS.SETTINGS.ROUTES.EVENTS.CONVERSATION_RESOLVED.LABEL'),
    hint: t('CRM_FUNNELS.SETTINGS.ROUTES.EVENTS.CONVERSATION_RESOLVED.HINT'),
  },
  conversation_reopened: {
    label: t('CRM_FUNNELS.SETTINGS.ROUTES.EVENTS.CONVERSATION_REOPENED.LABEL'),
    hint: t('CRM_FUNNELS.SETTINGS.ROUTES.EVENTS.CONVERSATION_REOPENED.HINT'),
  },
  case_opened: {
    label: t('CRM_FUNNELS.SETTINGS.ROUTES.EVENTS.CASE_OPENED.LABEL'),
    hint: t('CRM_FUNNELS.SETTINGS.ROUTES.EVENTS.CASE_OPENED.HINT'),
  },
  followup_no_reply: {
    label: t('CRM_FUNNELS.SETTINGS.ROUTES.EVENTS.FOLLOWUP_NO_REPLY.LABEL'),
    hint: t('CRM_FUNNELS.SETTINGS.ROUTES.EVENTS.FOLLOWUP_NO_REPLY.HINT'),
  },
  appointment_scheduled: {
    label: t('CRM_FUNNELS.SETTINGS.ROUTES.EVENTS.APPOINTMENT_SCHEDULED.LABEL'),
    hint: t('CRM_FUNNELS.SETTINGS.ROUTES.EVENTS.APPOINTMENT_SCHEDULED.HINT'),
  },
  appointment_no_show: {
    label: t('CRM_FUNNELS.SETTINGS.ROUTES.EVENTS.APPOINTMENT_NO_SHOW.LABEL'),
    hint: t('CRM_FUNNELS.SETTINGS.ROUTES.EVENTS.APPOINTMENT_NO_SHOW.HINT'),
  },
});

const events = computed(() => {
  const texts = eventTexts();
  return ROUTABLE_EVENTS.map(event => ({
    event,
    ...texts[event],
    comingSoon: ROUTABLE_EVENTS_COMING_SOON.includes(event),
  }));
});

const stageOptions = computed(() => [
  { value: NO_VALUE, label: t('CRM_FUNNELS.SETTINGS.ROUTES.DO_NOTHING') },
  ...stages.value.map(stage => ({ value: stage.id, label: stage.name })),
]);

const onSubmit = async () => {
  isSaving.value = true;
  saveError.value = '';
  try {
    const { data } = await CrmFunnelsAPI.update(props.funnel.id, {
      event_routes: routesPayload(values.value),
    });
    emit('updated', data);
    values.value = routesFormValues(data.event_routes, data.stages);
    useAlert(t('CRM_FUNNELS.SETTINGS.ROUTES.SAVED'));
  } catch (error) {
    saveError.value = apiErrorMessage(error, t('CRM_FUNNELS.GENERIC_ERROR'));
  } finally {
    isSaving.value = false;
  }
};
</script>

<template>
  <form class="flex flex-col gap-4" novalidate @submit.prevent="onSubmit">
    <p class="text-sm text-n-slate-11 mb-0">
      {{ t('CRM_FUNNELS.SETTINGS.ROUTES.DESCRIPTION') }}
    </p>
    <p v-if="!stages.length" class="text-sm text-n-slate-11 mb-0">
      {{ t('CRM_FUNNELS.SETTINGS.ROUTES.NO_STAGES') }}
    </p>
    <ul
      v-else
      class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
    >
      <li
        v-for="item in events"
        :key="item.event"
        class="flex flex-col gap-2 px-4 py-3 sm:flex-row sm:items-center sm:gap-4"
        :data-event="item.event"
      >
        <div class="flex flex-col flex-1 min-w-0 gap-0.5">
          <span class="flex flex-wrap items-center gap-2">
            <span
              :id="`crm-route-${item.event}`"
              class="text-sm font-medium text-n-slate-12"
            >
              {{ item.label }}
            </span>
            <span
              v-if="item.comingSoon"
              class="px-1.5 py-0.5 text-xs rounded-md bg-n-alpha-2 text-n-slate-11"
              :title="t('CRM_FUNNELS.SETTINGS.ROUTES.COMING_SOON_HINT')"
            >
              {{ t('CRM_FUNNELS.SETTINGS.ROUTES.COMING_SOON') }}
            </span>
          </span>
          <span class="text-sm text-n-slate-11">{{ item.hint }}</span>
        </div>
        <Select
          v-model="values[item.event]"
          class="sm:!w-56 !w-full [&>select]:w-full"
          :options="stageOptions"
          :placeholder="t('CRM_FUNNELS.SELECT_PLACEHOLDER')"
          :aria-label="
            t('CRM_FUNNELS.SETTINGS.ROUTES.SELECT_LABEL', {
              event: item.label,
            })
          "
          :disabled="isSaving"
        />
      </li>
    </ul>
    <p v-if="saveError" role="alert" class="text-sm text-n-ruby-11 mb-0">
      {{ saveError }}
    </p>
    <div v-if="stages.length">
      <Button
        type="submit"
        :label="t('CRM_FUNNELS.SETTINGS.ROUTES.SAVE')"
        :is-loading="isSaving"
        :disabled="isSaving"
      />
    </div>
  </form>
</template>

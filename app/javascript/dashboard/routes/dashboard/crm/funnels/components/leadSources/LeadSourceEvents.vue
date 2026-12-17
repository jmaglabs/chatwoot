<script setup>
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import { useFunnelFormat } from '../../composables/useFunnelFormat';
import { ROUTES } from '../../helpers/constants';
import { EVENT_TONE_CLASSES, eventTone } from '../../helpers/leadSources';

// "Últimos recebimentos": the last deliveries of a source, newest first.
defineProps({
  events: { type: Array, default: () => [] },
  isLoading: { type: Boolean, default: false },
  hasError: { type: Boolean, default: false },
});

const emit = defineEmits(['reload']);

const { t } = useI18n();
const { accountScopedRoute } = useAccount();
const { dateTime } = useFunnelFormat();

const statusTexts = () => ({
  accepted: t('CRM_LEAD_SOURCES.EVENTS.STATUS.ACCEPTED'),
  rejected: t('CRM_LEAD_SOURCES.EVENTS.STATUS.REJECTED'),
  test: t('CRM_LEAD_SOURCES.EVENTS.STATUS.TEST'),
});

// Plain words for each code; codes the screen does not know get a generic text.
const errorTexts = () => ({
  missing_contact_data: t(
    'CRM_LEAD_SOURCES.EVENTS.ERRORS.MISSING_CONTACT_DATA'
  ),
  invalid_payload: t('CRM_LEAD_SOURCES.EVENTS.ERRORS.INVALID_PAYLOAD'),
  stage_missing: t('CRM_LEAD_SOURCES.EVENTS.ERRORS.STAGE_MISSING'),
  no_rule: t('CRM_LEAD_SOURCES.EVENTS.ERRORS.NO_RULE'),
  conversation_not_created: t(
    'CRM_LEAD_SOURCES.EVENTS.ERRORS.CONVERSATION_NOT_CREATED'
  ),
});

const statusLabel = event => statusTexts()[event.status] || '';

// Codes that list the fields the lead missed or sent with a wrong value.
const FIELD_ERRORS = {
  missing_required_fields: 'MISSING_REQUIRED_FIELDS',
  invalid_fields: 'INVALID_FIELDS',
};

const detail = event => {
  if (!event.error_code) return '';
  const fieldError = FIELD_ERRORS[event.error_code];
  if (fieldError) {
    return t(`CRM_LEAD_SOURCES.EVENTS.ERRORS.${fieldError}`, {
      fields: (event.error_fields || []).join(', '),
    });
  }
  return (
    errorTexts()[event.error_code] ||
    t('CRM_LEAD_SOURCES.EVENTS.ERRORS.UNKNOWN')
  );
};

const taskRoute = task =>
  accountScopedRoute(ROUTES.TASK, {
    funnelId: task.funnel_id,
    taskId: task.id,
  });
</script>

<template>
  <section
    class="flex flex-col gap-3"
    aria-labelledby="crm-lead-source-events-title"
  >
    <div class="flex items-center gap-2">
      <h2
        id="crm-lead-source-events-title"
        class="flex-1 text-base font-medium text-n-slate-12 mb-0"
      >
        {{ t('CRM_LEAD_SOURCES.EVENTS.TITLE') }}
      </h2>
      <Button
        :label="t('CRM_LEAD_SOURCES.EVENTS.RELOAD')"
        icon="i-lucide-rotate-cw"
        size="xs"
        color="slate"
        variant="ghost"
        type="button"
        :disabled="isLoading"
        @click="emit('reload')"
      />
    </div>

    <div v-if="isLoading && !events.length" class="flex justify-center py-6">
      <Spinner />
    </div>
    <p
      v-else-if="hasError"
      role="alert"
      class="py-6 text-sm text-center text-n-ruby-11 mb-0"
    >
      {{ t('CRM_LEAD_SOURCES.EVENTS.LOAD_ERROR') }}
    </p>
    <p
      v-else-if="!events.length"
      class="py-6 text-sm text-center text-n-slate-11 mb-0"
    >
      {{ t('CRM_LEAD_SOURCES.EVENTS.EMPTY') }}
    </p>
    <div v-else class="overflow-x-auto border rounded-xl border-n-weak">
      <table class="w-full m-0 text-sm border-collapse">
        <thead>
          <tr class="text-start text-n-slate-11">
            <th class="px-4 py-2 font-medium text-start">
              {{ t('CRM_LEAD_SOURCES.EVENTS.WHEN') }}
            </th>
            <th class="px-4 py-2 font-medium text-start">
              {{ t('CRM_LEAD_SOURCES.EVENTS.RESULT') }}
            </th>
            <th class="px-4 py-2 font-medium text-start">
              {{ t('CRM_LEAD_SOURCES.EVENTS.CONTACT') }}
            </th>
            <th class="px-4 py-2 font-medium text-start">
              {{ t('CRM_LEAD_SOURCES.EVENTS.CARD') }}
            </th>
          </tr>
        </thead>
        <tbody>
          <tr
            v-for="event in events"
            :key="event.id"
            class="border-t border-n-weak align-top"
            :data-status="event.status"
          >
            <td class="px-4 py-2 whitespace-nowrap text-n-slate-11">
              {{ dateTime(event.created_at) }}
            </td>
            <td class="px-4 py-2">
              <span
                class="inline-flex px-2 py-0.5 text-xs font-medium rounded-md"
                :class="EVENT_TONE_CLASSES[eventTone(event)]"
                :data-tone="eventTone(event)"
              >
                {{ statusLabel(event) }}
              </span>
              <span
                v-if="detail(event)"
                class="block mt-1 break-words text-n-slate-11"
                data-detail
              >
                {{ detail(event) }}
              </span>
            </td>
            <td class="px-4 py-2 text-n-slate-12">
              {{ event.contact?.name || t('CRM_LEAD_SOURCES.EVENTS.NONE') }}
            </td>
            <td class="px-4 py-2">
              <RouterLink
                v-if="event.task"
                :to="taskRoute(event.task)"
                class="text-n-slate-12 hover:underline"
              >
                {{ event.task.title }}
              </RouterLink>
              <span v-else class="text-n-slate-11">
                {{ t('CRM_LEAD_SOURCES.EVENTS.NONE') }}
              </span>
            </td>
          </tr>
        </tbody>
      </table>
    </div>
  </section>
</template>

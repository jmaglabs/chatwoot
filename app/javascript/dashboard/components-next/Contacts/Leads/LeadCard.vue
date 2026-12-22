<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { useLeadMark } from 'dashboard/composables/useLeadMark';
import { formatCents } from 'dashboard/routes/dashboard/crm/goals/helpers';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import LastActivity from 'dashboard/components-next/listing/LastActivity.vue';
import RowMenu from 'dashboard/components-next/listing/RowMenu.vue';
import LeadPicker from './LeadPicker.vue';

// One lead on the board. The menu moves it without dragging (keyboard and phone).
const props = defineProps({
  lead: { type: Object, required: true },
});

const emit = defineEmits(['move', 'temperature']);

const { t, locale } = useI18n();
const route = useRoute();
const { can } = usePolicy();
const { originText, lostReasonText, leadOptions } = useLeadMark();

const mark = computed(() => props.lead.leadMark);
const name = computed(() => props.lead.name || t('LISTING.CONTACTS.UNNAMED'));
const contactRoute = computed(() => ({
  name: 'contacts_edit',
  params: { accountId: route.params.accountId, contactId: props.lead.id },
}));
const ownerName = computed(() => mark.value.owner?.availableName || '');
const menuItems = computed(() => leadOptions('status', mark.value.status));

const move = status => {
  if (status !== mark.value.status) emit('move', status);
};
</script>

<template>
  <article
    class="flex flex-col gap-2 p-3 rounded-lg bg-n-solid-2 outline outline-1 -outline-offset-1 outline-n-weak hover:outline-n-slate-6"
    :class="{ 'cursor-grab': can('contact_edit') }"
    :data-testid="`lead-card-${lead.id}`"
  >
    <div class="flex items-start justify-between gap-1">
      <router-link
        :to="contactRoute"
        draggable="false"
        class="min-w-0 text-sm font-medium break-words text-n-slate-12 hover:text-n-blue-11"
      >
        {{ name }}
      </router-link>
      <RowMenu
        v-if="can('contact_edit')"
        :items="menuItems"
        :label="t('CRM_LEADS.BOARD.MOVE', { name })"
        class="-mt-1.5 -me-1.5 shrink-0"
        data-no-drag
        data-testid="lead-card-move"
        @select="move"
      />
    </div>
    <span v-if="lead.phoneNumber" class="text-xs text-n-slate-11">
      {{ lead.phoneNumber }}
    </span>
    <span class="text-xs break-words text-n-slate-11">
      {{ originText(mark.origin, mark.originName) }}
    </span>
    <span v-if="mark.lostReason" class="text-xs break-words text-n-slate-11">
      {{
        t('CRM_LEADS.BOARD.LOST_REASON', {
          reason: lostReasonText(mark.lostReason, mark.lostReasonText),
        })
      }}
    </span>
    <span
      v-if="mark.openValueCents"
      class="text-xs font-medium tabular-nums text-n-slate-12"
    >
      {{
        t('CRM_LEADS.BOARD.OPEN_VALUE', {
          value: formatCents(mark.openValueCents, locale),
        })
      }}
    </span>
    <div class="flex items-center justify-between gap-2">
      <LeadPicker
        field="temperature"
        :value="mark.temperature || ''"
        :auto="!!mark.temperature && !!mark.temperatureAuto"
        :name="name"
        class="-ms-1"
        data-no-drag
        @select="emit('temperature', $event)"
      />
      <span
        v-if="ownerName"
        class="inline-flex shrink-0"
        :title="t('CRM_LEADS.BOARD.OWNER', { name: ownerName })"
      >
        <Avatar :name="ownerName" :size="20" rounded-full />
        <span class="sr-only">
          {{ t('CRM_LEADS.BOARD.OWNER', { name: ownerName }) }}
        </span>
      </span>
    </div>
    <span
      v-if="lead.lastActivityAt"
      class="inline-flex items-center gap-1 text-xs text-n-slate-11"
    >
      <Icon icon="i-lucide-clock" class="size-3 shrink-0" />
      <LastActivity :time="lead.lastActivityAt" />
    </span>
  </article>
</template>

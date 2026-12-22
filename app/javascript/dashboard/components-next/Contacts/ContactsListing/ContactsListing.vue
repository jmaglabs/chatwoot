<script setup>
import { computed, nextTick, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { useLocale } from 'shared/composables/useLocale';
import countries from 'shared/constants/countries';
import { formatCents } from 'dashboard/routes/dashboard/crm/goals/helpers';

import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import Flag from 'dashboard/components-next/flag/Flag.vue';
import ComposeConversation from 'dashboard/components-next/NewConversation/ComposeConversation.vue';
import LastActivity from 'dashboard/components-next/listing/LastActivity.vue';
import ListingTable from 'dashboard/components-next/listing/ListingTable.vue';
import RowLabels from 'dashboard/components-next/listing/RowLabels.vue';
import RowMenu from 'dashboard/components-next/listing/RowMenu.vue';
import SituationBadge from 'dashboard/components-next/listing/SituationBadge.vue';
import LeadMarkInfo from 'dashboard/components-next/Contacts/ContactsCard/LeadMarkInfo.vue';
import LeadNextStepInfo from 'dashboard/components-next/Contacts/Leads/LeadNextStepInfo.vue';
import LeadPicker from 'dashboard/components-next/Contacts/Leads/LeadPicker.vue';
import EditContactDialog from './EditContactDialog.vue';
import ContactOtherNames from 'dashboard/components-next/Contacts/ContactNames/ContactOtherNames.vue';
import InternalNameLock from 'dashboard/components-next/Contacts/ContactNames/InternalNameLock.vue';
import { contactDisplayName } from 'dashboard/helper/contactNames';

const props = defineProps({
  contacts: { type: Array, required: true },
  isLeadsView: { type: Boolean, default: false },
});

const emit = defineEmits(['delete', 'changeLead']);

// Rows of the Contacts and Leads pages. Marks, order and loading are attributes of
// ListingTable and go straight to it.
defineOptions({ inheritAttrs: false });

const COUNTRIES = Object.fromEntries(countries.map(item => [item.id, item]));
const DETAIL_ROUTES = {
  contacts_dashboard_segments_index: 'contacts_edit_segment',
  contacts_dashboard_labels_index: 'contacts_edit_label',
};

const { t, locale } = useI18n();
const { resolvedLocale } = useLocale();
const route = useRoute();
const router = useRouter();
const { can } = usePolicy();
const isSelectable = computed(() =>
  ['contact_edit', 'contact_export', 'contact_delete'].some(can)
);

const editDialogRef = ref(null);
const messagedId = ref(null);

const column = (key, label, extra) => ({
  key,
  label: t(`LISTING.CONTACTS.COLUMNS.${label}`),
  ...extra,
});
const nameColumn = () =>
  column('name', 'NAME', {
    sortKey: 'name',
    width: 'min-w-40',
  });
const phoneColumn = extra =>
  column('phone', 'PHONE', {
    sortKey: 'phone_number',
    isEmpty: ({ phoneNumber }) => !phoneNumber,
    ...extra,
  });
const labelsColumn = extra =>
  column('labels', 'LABELS', {
    width: 'min-w-28',
    isEmpty: ({ labels }) => !labels?.length,
    ...extra,
  });
const lastActivityColumn = () =>
  column('lastActivity', 'LAST_ACTIVITY', {
    sortKey: 'last_activity_at',
    sortDescendingFirst: true,
    showLabel: true,
    isEmpty: ({ lastActivityAt }) => !lastActivityAt,
  });

const contactColumns = () => [
  nameColumn(),
  { key: 'situation', label: t('LISTING.SITUATION.LABEL') },
  phoneColumn(),
  column('email', 'EMAIL', {
    sortKey: 'email',
    width: 'min-w-36',
    isEmpty: ({ email }) => !email,
  }),
  column('company', 'COMPANY', {
    sortKey: 'company_name',
    width: 'min-w-24',
    foldBelow: 1000,
    isEmpty: ({ additionalAttributes }) => !additionalAttributes?.companyName,
  }),
  labelsColumn(),
  lastActivityColumn(),
];
// The work on a lead first. Phone and labels go under the name when space is short.
const leadColumns = () => [
  nameColumn(),
  column('leadStatus', 'LEAD_STATUS', {
    sortKey: 'lead_status_changed_at',
    sortDescendingFirst: true,
  }),
  column('leadTemperature', 'LEAD_TEMPERATURE'),
  phoneColumn({ foldBelow: 1500 }),
  column('leadOwner', 'LEAD_OWNER', {
    width: 'min-w-24',
    showLabel: true,
    isEmpty: ({ leadMark }) => !leadMark?.owner,
  }),
  column('leadNextStep', 'LEAD_NEXT_STEP', {
    sortKey: 'lead_next_step_at',
    width: 'min-w-32',
    showLabel: true,
    isEmpty: ({ leadMark }) => !leadMark?.nextStep && !leadMark?.nextStepAt,
  }),
  column('leadMark', 'LEAD_MARK', {
    sortKey: 'lead_marked_at',
    sortDescendingFirst: true,
    width: 'min-w-28',
    isEmpty: ({ leadMark }) => !leadMark,
  }),
  column('openValue', 'OPEN_VALUE', {
    showLabel: true,
    isEmpty: ({ leadMark }) => !leadMark?.openValueCents,
  }),
  labelsColumn({ foldBelow: 1300 }),
  lastActivityColumn(),
];
const columns = computed(() =>
  props.isLeadsView ? leadColumns() : contactColumns()
);

const menuItems = computed(() => [
  {
    key: 'view',
    label: t('LISTING.CONTACTS.MENU.VIEW'),
    icon: 'i-lucide-eye',
  },
  {
    key: 'message',
    label: t('LISTING.CONTACTS.MENU.MESSAGE'),
    icon: 'i-lucide-message-square-plus',
  },
  ...(can('contact_edit')
    ? [
        {
          key: 'edit',
          label: t('LISTING.CONTACTS.MENU.EDIT'),
          icon: 'i-lucide-pencil',
        },
      ]
    : []),
  ...(can('contact_delete')
    ? [
        {
          key: 'delete',
          label: t('LISTING.CONTACTS.MENU.DELETE'),
          icon: 'i-lucide-trash-2',
          isDanger: true,
        },
      ]
    : []),
]);

// Internal name, else name, else WhatsApp name, else phone.
const contactName = contact =>
  contactDisplayName(contact) || t('LISTING.CONTACTS.UNNAMED');
const contactRoute = ({ id }) => ({
  name: DETAIL_ROUTES[route.name] || 'contacts_edit',
  params: {
    accountId: route.params.accountId,
    contactId: id,
    ...(route.params.segmentId && { segmentId: route.params.segmentId }),
    ...(route.params.label && { label: route.params.label }),
  },
  query: route.query,
});

// Presence changes on the screen without another request.
const situationOf = ({ situations, availabilityStatus }) =>
  situations?.[availabilityStatus === 'online' ? 'online' : 'offline'] || '';

const countryOf = ({ additionalAttributes }) => {
  const { country, countryCode } = additionalAttributes || {};
  return COUNTRIES[country] || COUNTRIES[countryCode];
};
const countryNames = computed(
  () => new Intl.DisplayNames([resolvedLocale.value], { type: 'region' })
);
const locationOf = contact =>
  [
    contact.additionalAttributes?.city,
    countryNames.value.of(countryOf(contact).id),
  ]
    .filter(Boolean)
    .join(', ');

const openComposer = async ({ el }) => {
  await nextTick();
  el.click();
};

const onMenu = (key, contact) => {
  if (key === 'view') router.push(contactRoute(contact));
  if (key === 'message') messagedId.value = contact.id;
  if (key === 'edit') editDialogRef.value.open(contact);
  if (key === 'delete') emit('delete', contact);
};
</script>

<template>
  <div>
    <ListingTable
      :is-selectable="isSelectable"
      :columns="columns"
      :rows="contacts"
      :row-name="contactName"
      :row-route="contactRoute"
      :caption="
        isLeadsView
          ? t('LISTING.CONTACTS.LEADS_CAPTION')
          : t('LISTING.CONTACTS.CAPTION')
      "
      v-bind="$attrs"
    >
      <template #cell-name="{ row }">
        <div class="flex items-center gap-3">
          <Avatar
            :name="contactName(row)"
            :src="row.thumbnail"
            :size="32"
            :status="row.availabilityStatus"
            hide-offline-status
            class="shrink-0"
          />
          <div class="min-w-0">
            <InternalNameLock :contact="row" class="me-1" />
            <router-link
              :to="contactRoute(row)"
              class="text-sm font-medium break-words text-n-slate-12 hover:text-n-blue-11"
            >
              {{ contactName(row) }}
            </router-link>
            <ContactOtherNames :contact="row" />
            <span
              v-if="countryOf(row)"
              class="flex items-center gap-1.5 text-xs text-n-slate-11"
            >
              <Flag :country="countryOf(row).id" class="size-3 shrink-0" />
              {{ locationOf(row) }}
            </span>
          </div>
        </div>
      </template>
      <template #cell-situation="{ row }">
        <SituationBadge :situation="situationOf(row)" />
      </template>
      <template #cell-leadStatus="{ row }">
        <LeadPicker
          field="status"
          :value="row.leadMark?.status"
          :name="contactName(row)"
          @select="emit('changeLead', row, { status: $event })"
        />
      </template>
      <template #cell-leadTemperature="{ row }">
        <LeadPicker
          field="temperature"
          :value="row.leadMark?.temperature || ''"
          :auto="!!row.leadMark?.temperature && !!row.leadMark?.temperatureAuto"
          :name="contactName(row)"
          @select="emit('changeLead', row, { temperature: $event })"
        />
      </template>
      <template #cell-leadOwner="{ row }">
        <span class="break-words">{{ row.leadMark.owner.availableName }}</span>
      </template>
      <template #cell-leadNextStep="{ row }">
        <LeadNextStepInfo :lead-mark="row.leadMark" />
      </template>
      <template #cell-openValue="{ row }">
        <span class="whitespace-nowrap tabular-nums">
          {{ formatCents(row.leadMark.openValueCents, locale) }}
        </span>
      </template>
      <template #cell-leadMark="{ row, isCompact }">
        <LeadMarkInfo :lead-mark="row.leadMark" :stacked="!isCompact" />
      </template>
      <template #cell-phone="{ row }">
        <span class="whitespace-nowrap">{{ row.phoneNumber }}</span>
      </template>
      <template #cell-email="{ row }">
        <span class="[overflow-wrap:anywhere]">{{ row.email }}</span>
      </template>
      <template #cell-company="{ row }">
        <span class="break-words">
          {{ row.additionalAttributes.companyName }}
        </span>
      </template>
      <template #cell-labels="{ row }">
        <RowLabels :titles="row.labels" />
      </template>
      <template #cell-lastActivity="{ row }">
        <LastActivity :time="row.lastActivityAt" />
      </template>
      <template #menu="{ row }">
        <RowMenu
          :items="menuItems"
          :label="t('LISTING.ROW_MENU', { name: contactName(row) })"
          @select="onMenu($event, row)"
        />
        <ComposeConversation
          v-if="messagedId === row.id"
          :contact-id="String(row.id)"
          @close="messagedId = null"
        >
          <template #trigger>
            <span
              class="block h-0"
              aria-hidden="true"
              @vue:mounted="openComposer"
            />
          </template>
        </ComposeConversation>
      </template>
    </ListingTable>
    <EditContactDialog ref="editDialogRef" />
  </div>
</template>

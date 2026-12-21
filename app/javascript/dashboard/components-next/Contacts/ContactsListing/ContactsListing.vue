<script setup>
import { computed, nextTick, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { useLocale } from 'shared/composables/useLocale';
import countries from 'shared/constants/countries';

import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import Flag from 'dashboard/components-next/flag/Flag.vue';
import ComposeConversation from 'dashboard/components-next/NewConversation/ComposeConversation.vue';
import LastActivity from 'dashboard/components-next/listing/LastActivity.vue';
import ListingTable from 'dashboard/components-next/listing/ListingTable.vue';
import RowLabels from 'dashboard/components-next/listing/RowLabels.vue';
import RowMenu from 'dashboard/components-next/listing/RowMenu.vue';
import SituationBadge from 'dashboard/components-next/listing/SituationBadge.vue';
import LeadMarkInfo from 'dashboard/components-next/Contacts/ContactsCard/LeadMarkInfo.vue';
import EditContactDialog from './EditContactDialog.vue';

const props = defineProps({
  contacts: { type: Array, required: true },
  isLeadsView: { type: Boolean, default: false },
});

const emit = defineEmits(['delete']);

// Rows of the Contacts and Leads pages. Marks, order and loading are attributes of
// ListingTable and go straight to it.
defineOptions({ inheritAttrs: false });

const COUNTRIES = Object.fromEntries(countries.map(item => [item.id, item]));
const DETAIL_ROUTES = {
  contacts_dashboard_segments_index: 'contacts_edit_segment',
  contacts_dashboard_labels_index: 'contacts_edit_label',
};

const { t } = useI18n();
const { resolvedLocale } = useLocale();
const route = useRoute();
const router = useRouter();
const { can } = usePolicy();
const isSelectable = computed(() =>
  ['contact_edit', 'contact_export', 'contact_delete'].some(can)
);

const editDialogRef = ref(null);
const messagedId = ref(null);

const columns = computed(() => [
  {
    key: 'name',
    label: t('LISTING.CONTACTS.COLUMNS.NAME'),
    sortKey: 'name',
    width: 'min-w-40',
  },
  { key: 'situation', label: t('LISTING.SITUATION.LABEL') },
  ...(props.isLeadsView
    ? [
        {
          key: 'leadMark',
          label: t('LISTING.CONTACTS.COLUMNS.LEAD_MARK'),
          sortKey: 'lead_marked_at',
          sortDescendingFirst: true,
          width: 'min-w-28',
          isEmpty: ({ leadMark }) => !leadMark,
        },
      ]
    : []),
  {
    key: 'phone',
    label: t('LISTING.CONTACTS.COLUMNS.PHONE'),
    sortKey: 'phone_number',
    isEmpty: ({ phoneNumber }) => !phoneNumber,
  },
  {
    key: 'email',
    label: t('LISTING.CONTACTS.COLUMNS.EMAIL'),
    sortKey: 'email',
    width: 'min-w-36',
    isEmpty: ({ email }) => !email,
  },
  {
    key: 'company',
    label: t('LISTING.CONTACTS.COLUMNS.COMPANY'),
    sortKey: 'company_name',
    width: 'min-w-24',
    foldBelow: props.isLeadsView ? 1160 : 1000,
    isEmpty: ({ additionalAttributes }) => !additionalAttributes?.companyName,
  },
  {
    key: 'labels',
    label: t('LISTING.CONTACTS.COLUMNS.LABELS'),
    width: 'min-w-28',
    isEmpty: ({ labels }) => !labels?.length,
  },
  {
    key: 'lastActivity',
    label: t('LISTING.CONTACTS.COLUMNS.LAST_ACTIVITY'),
    sortKey: 'last_activity_at',
    sortDescendingFirst: true,
    showLabel: true,
    isEmpty: ({ lastActivityAt }) => !lastActivityAt,
  },
]);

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

const contactName = ({ name }) => name || t('LISTING.CONTACTS.UNNAMED');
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
            <router-link
              :to="contactRoute(row)"
              class="text-sm font-medium break-words text-n-slate-12 hover:text-n-blue-11"
            >
              {{ contactName(row) }}
            </router-link>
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

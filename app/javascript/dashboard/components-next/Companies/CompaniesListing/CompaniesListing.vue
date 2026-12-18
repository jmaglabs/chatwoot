<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { useNumberFormatter } from 'shared/composables/useNumberFormatter';
import { getCompanyProfile } from 'dashboard/components-next/Companies/helpers/companyHelper';

import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import Flag from 'dashboard/components-next/flag/Flag.vue';
import LastActivity from 'dashboard/components-next/listing/LastActivity.vue';
import ListingTable from 'dashboard/components-next/listing/ListingTable.vue';
import RowMenu from 'dashboard/components-next/listing/RowMenu.vue';
import SituationBadge from 'dashboard/components-next/listing/SituationBadge.vue';

// Rows of the Companies page. Marks, order and loading are attributes of ListingTable
// and go straight to it.
defineProps({
  companies: { type: Array, required: true },
});

const emit = defineEmits(['delete']);

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const { checkPermissions } = usePolicy();
const { formatFullNumber } = useNumberFormatter();

const columns = computed(() => [
  {
    key: 'name',
    label: t('LISTING.COMPANIES.COLUMNS.NAME'),
    sortKey: 'name',
    width: 'min-w-64',
  },
  { key: 'situation', label: t('LISTING.SITUATION.LABEL') },
  {
    key: 'domain',
    label: t('LISTING.COMPANIES.COLUMNS.DOMAIN'),
    sortKey: 'domain',
    width: 'min-w-40',
    isEmpty: ({ domain }) => !domain,
  },
  {
    key: 'contacts',
    label: t('LISTING.COMPANIES.COLUMNS.CONTACTS'),
    sortKey: 'contacts_count',
    sortDescendingFirst: true,
    showLabel: true,
  },
  {
    key: 'lastActivity',
    label: t('LISTING.COMPANIES.COLUMNS.LAST_ACTIVITY'),
    sortKey: 'last_activity_at',
    sortDescendingFirst: true,
    showLabel: true,
    isEmpty: ({ lastActivityAt }) => !lastActivityAt,
  },
]);

const menuItems = computed(() => [
  {
    key: 'view',
    label: t('LISTING.COMPANIES.MENU.VIEW'),
    icon: 'i-lucide-eye',
  },
  ...(checkPermissions(['administrator'])
    ? [
        {
          key: 'delete',
          label: t('LISTING.COMPANIES.MENU.DELETE'),
          icon: 'i-lucide-trash-2',
          isDanger: true,
        },
      ]
    : []),
]);

const companyName = ({ name }) => name || t('COMPANIES.UNNAMED');
const companyRoute = ({ id }) => ({
  name: 'companies_dashboard_show',
  params: { accountId: route.params.accountId, companyId: id },
});

const profileOf = ({ additionalAttributes }) =>
  getCompanyProfile(additionalAttributes);
const factsOf = company => {
  const { industry, employees } = profileOf(company);
  return [
    industry,
    employees && t('COMPANIES.CARD.EMPLOYEES', { count: employees }),
  ]
    .filter(Boolean)
    .join(' · ');
};

const onMenu = (key, company) => {
  if (key === 'view') router.push(companyRoute(company));
  if (key === 'delete') emit('delete', company);
};
</script>

<template>
  <ListingTable
    :columns="columns"
    :rows="companies"
    :row-name="companyName"
    :row-route="companyRoute"
    :caption="t('LISTING.COMPANIES.CAPTION')"
  >
    <template #cell-name="{ row }">
      <div class="flex items-center gap-3">
        <Avatar
          :name="companyName(row)"
          :src="row.avatarUrl"
          :size="32"
          hide-offline-status
          class="shrink-0"
        />
        <div class="flex flex-col min-w-0 text-xs text-n-slate-11">
          <router-link
            :to="companyRoute(row)"
            class="text-sm font-medium break-words text-n-slate-12 hover:text-n-blue-11"
          >
            {{ companyName(row) }}
          </router-link>
          <span v-if="row.description" class="break-words line-clamp-2">
            {{ row.description }}
          </span>
          <span v-if="factsOf(row)" class="break-words">
            {{ factsOf(row) }}
          </span>
          <span
            v-if="profileOf(row).location"
            class="flex items-center gap-1.5 min-w-0"
          >
            <Flag
              v-if="profileOf(row).countryCode"
              :country="profileOf(row).countryCode"
              class="size-3 shrink-0"
            />
            {{ profileOf(row).location }}
          </span>
        </div>
      </div>
    </template>
    <template #cell-situation="{ row }">
      <SituationBadge :situation="row.situation" type="COMPANY" />
    </template>
    <template #cell-domain="{ row }">
      <span class="[overflow-wrap:anywhere]">{{ row.domain }}</span>
    </template>
    <template #cell-contacts="{ row }">
      <span class="tabular-nums">
        {{ formatFullNumber(row.contactsCount || 0) }}
      </span>
    </template>
    <template #cell-lastActivity="{ row }">
      <LastActivity :time="row.lastActivityAt" />
    </template>
    <template #menu="{ row }">
      <RowMenu
        :items="menuItems"
        :label="t('LISTING.ROW_MENU', { name: companyName(row) })"
        @select="onMenu($event, row)"
      />
    </template>
  </ListingTable>
</template>

<script setup>
import { computed, ref } from 'vue';
import { useElementSize } from '@vueuse/core';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAccount } from 'dashboard/composables/useAccount';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { useTwilioDialer } from 'dashboard/composables/useTwilioDialer';
import { useTwilioVoiceOrigins } from 'dashboard/composables/useTwilioVoiceCall';
import { formatCallDuration } from 'dashboard/composables/useWhatsappVoiceCall';
import { useExactTimestamp } from 'shared/composables/useExactTimestamp';

import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import ChannelIcon from 'dashboard/components-next/icon/ChannelIcon.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import CallCaptures from 'dashboard/components-next/message/bubbles/CallCaptures.vue';
import ListingTable from 'dashboard/components-next/listing/ListingTable.vue';
import RowMenu from 'dashboard/components-next/listing/RowMenu.vue';
import { CALL_CONVERSATION_ROUTE } from 'dashboard/routes/dashboard/conversation/helpers/channelHome';
import { CALL_SITUATION_STYLES } from '../callSituation';
import CallLogCaptures from './CallLogCaptures.vue';
import CallLogCards from './CallLogCards.vue';

// Rows of the "Ligações" page: the table where it fits, short cards in days on a
// phone. Order and loading are attributes of ListingTable and go straight to it.
const props = defineProps({
  calls: { type: Array, required: true },
  activeSort: { type: String, default: '' },
  isLoading: { type: Boolean, default: false },
});
defineOptions({ inheritAttrs: false });

// The same width as the compact list of ListingTable.
const CARDS_BELOW = 880;
const containerRef = ref(null);
const { width } = useElementSize(containerRef);
const showsCards = computed(() => width.value > 0 && width.value < CARDS_BELOW);
// Days only make sense when the calls come in the order of the time.
const inDays = computed(
  () => !props.activeSort || props.activeSort === 'created_at'
);

const { t } = useI18n();
const { can } = usePolicy();
const router = useRouter();
const { accountScopedRoute } = useAccount();
const exactTimestamp = useExactTimestamp();

const columns = computed(() => [
  { key: 'number', label: t('CALL_LOG.COLUMNS.NUMBER'), isTableOnly: true },
  {
    key: 'contact',
    label: t('CALL_LOG.COLUMNS.CONTACT'),
    width: 'min-w-36',
  },
  { key: 'call', label: t('CALL_LOG.COLUMNS.CALL'), width: 'min-w-36' },
  {
    key: 'situation',
    label: t('CALL_LOG.COLUMNS.SITUATION'),
    width: 'min-w-32',
  },
  {
    key: 'when',
    label: t('CALL_LOG.COLUMNS.WHEN'),
    sortKey: 'created_at',
    sortDescendingFirst: true,
    width: 'min-w-28',
  },
  {
    key: 'duration',
    label: t('CALL_LOG.COLUMNS.DURATION'),
    sortKey: 'duration',
    sortDescendingFirst: true,
    showLabel: true,
    isEmpty: ({ duration_seconds: seconds }) => seconds === null,
  },
  ...(can('call_recording')
    ? [
        {
          key: 'captures',
          label: t('CALL_LOG.COLUMNS.CAPTURES'),
          width: 'w-48',
          isEmpty: ({ recording, transcript }) => !recording && !transcript,
        },
      ]
    : []),
]);

const nameOf = ({ contact, number }) =>
  contact?.name || number || t('CALL_LOG.ROW.UNKNOWN');
// The number is the one of the call; the contact may have another one today.
const numberOf = call => {
  const number = call.number || call.contact?.phone_number;
  return number === nameOf(call) ? '' : number;
};

// A phone call opens inside "Ligações": its conversation is in no list of "Conversas".
const conversationRoute = ({ conversation_id: id, source }) =>
  id
    ? accountScopedRoute(
        source === 'twilio' ? CALL_CONVERSATION_ROUTE : 'inbox_conversation',
        { conversation_id: id }
      )
    : null;

const kindOf = ({ source, direction }) =>
  source === 'video' ? 'VIDEO' : direction.toUpperCase();
const KIND_ICONS = {
  VIDEO: 'i-lucide-video',
  INBOUND: 'i-lucide-phone-incoming',
  OUTBOUND: 'i-lucide-phone-outgoing',
};

// One call at a time: opening another one stops the audio that is playing.
const opened = ref({ id: null, kind: '' });
const isOpen = ({ id }) => id === opened.value.id;
const openCaptures = ({ id }, kind) => {
  opened.value = { id: kind ? id : null, kind };
};

// "Ligar de volta": phone calls only, from the inbox of the call. The Discador
// opens with both filled in; the person decides to dial.
const { canOpenDialer, openDialer } = useTwilioDialer();
const { origins } = useTwilioVoiceOrigins();
const canCallBack = ({ source, number, inbox }) =>
  source === 'twilio' &&
  canOpenDialer.value &&
  /^\+?\d{8,}$/.test(number || '') &&
  origins.value.some(({ id }) => id === inbox?.id);

const menuItems = call =>
  [
    canCallBack(call) && {
      key: 'call_back',
      label: t('CALL_LOG.MENU.CALL_BACK'),
      icon: 'i-lucide-phone',
    },
    call.conversation_id && {
      key: 'conversation',
      label: t('CALL_LOG.MENU.CONVERSATION'),
      icon: 'i-lucide-message-circle',
    },
    call.contact && {
      key: 'contact',
      label: t('CALL_LOG.MENU.CONTACT'),
      icon: 'i-lucide-user-round',
    },
  ].filter(Boolean);

const onMenu = (key, call) => {
  if (key === 'call_back') {
    openDialer({ inboxId: call.inbox.id, number: call.number });
    return;
  }
  router.push(
    key === 'contact'
      ? accountScopedRoute('contacts_edit', { contactId: call.contact.id })
      : conversationRoute(call)
  );
};
</script>

<template>
  <div ref="containerRef" class="w-full">
    <CallLogCards
      v-if="showsCards"
      :calls="calls"
      :in-days="inDays"
      :is-open="isOpen"
      :opened-kind="opened.kind"
      :row-name="nameOf"
      :row-route="conversationRoute"
      :kind-of="kindOf"
      :kind-icons="KIND_ICONS"
      :menu-items="menuItems"
      class="transition-opacity"
      :class="{ 'opacity-60': isLoading }"
      :aria-busy="isLoading"
      @open="openCaptures"
      @menu="onMenu"
      @go="router.push"
    />
    <ListingTable
      v-else
      v-bind="$attrs"
      :active-sort="activeSort"
      :is-loading="isLoading"
      :columns="columns"
      :rows="calls"
      :row-name="nameOf"
      :row-route="conversationRoute"
      :caption="t('CALL_LOG.CAPTION')"
      :is-selectable="false"
      :has-details="isOpen"
    >
      <template #cell-number="{ row }">
        <span class="font-medium tabular-nums text-n-slate-12">
          {{ t('CALL_LOG.ROW.NUMBER', { number: row.display_id }) }}
        </span>
      </template>
      <template #cell-contact="{ row }">
        <div class="flex items-center gap-3">
          <Avatar
            :name="row.contact?.name || ''"
            :src="row.contact?.thumbnail"
            :size="32"
            hide-offline-status
            class="shrink-0"
          />
          <div class="flex flex-col min-w-0">
            <router-link
              v-if="row.conversation_id"
              :to="conversationRoute(row)"
              class="text-sm font-medium [overflow-wrap:anywhere] text-n-slate-12 hover:text-n-blue-11"
            >
              {{ nameOf(row) }}
            </router-link>
            <span
              v-else
              class="text-sm font-medium [overflow-wrap:anywhere] text-n-slate-12"
            >
              {{ nameOf(row) }}
            </span>
            <span
              v-if="numberOf(row)"
              class="text-xs tabular-nums text-n-slate-11"
            >
              {{ numberOf(row) }}
            </span>
          </div>
        </div>
      </template>
      <template #cell-call="{ row }">
        <div class="flex flex-col min-w-0 gap-0.5">
          <span class="flex items-center gap-1.5 text-n-slate-12">
            <Icon
              :icon="KIND_ICONS[kindOf(row)]"
              class="size-4 shrink-0 text-n-slate-11"
            />
            {{ t(`CALL_LOG.KINDS.${kindOf(row)}`) }}
          </span>
          <span v-if="row.inbox" class="flex items-center gap-1.5 text-xs">
            <ChannelIcon :inbox="row.inbox" class="size-3.5 shrink-0" />
            <span class="sr-only">
              {{ t(`CALL_LOG.CHANNELS.${row.source.toUpperCase()}`) }}
            </span>
            <span class="min-w-0 [overflow-wrap:anywhere]">
              {{ row.inbox.name }}
            </span>
          </span>
        </div>
      </template>
      <template #cell-situation="{ row }">
        <div class="flex flex-col items-start gap-1">
          <span
            class="inline-flex items-center gap-1 px-2 py-0.5 rounded-full text-xs font-medium whitespace-nowrap"
            :class="CALL_SITUATION_STYLES[row.situation].badge"
          >
            <Icon
              :icon="CALL_SITUATION_STYLES[row.situation].icon"
              class="size-3 shrink-0"
            />
            {{ t(`CALL_LOG.SITUATIONS.${row.situation.toUpperCase()}`) }}
          </span>
          <span v-if="row.agent" class="text-xs [overflow-wrap:anywhere]">
            {{ t('CALL_LOG.ROW.AGENT', { name: row.agent.name }) }}
          </span>
          <span
            v-if="row.menu_choice"
            class="text-xs [overflow-wrap:anywhere]"
            data-test-id="call-log-menu-choice"
          >
            {{ t('CALL_MENUS.CALL.CHOSE', { choice: row.menu_choice }) }}
          </span>
        </div>
      </template>
      <template #cell-when="{ row }">
        <time :datetime="new Date(row.created_at * 1000).toISOString()">
          {{ exactTimestamp(row.created_at) }}
        </time>
      </template>
      <template #cell-duration="{ row }">
        <span class="tabular-nums">
          {{ formatCallDuration(row.duration_seconds) }}
        </span>
      </template>
      <template #cell-captures="{ row }">
        <CallLogCaptures
          :call="row"
          :is-open="isOpen(row)"
          @open="openCaptures(row, $event)"
        />
      </template>
      <template #details="{ row }">
        <CallCaptures
          :call-id="row.call_id"
          :number="row.display_id"
          :source="row.source"
          :recording="row.recording"
          :transcript="row.transcript"
          :parts="row.recording_parts || 1"
          :open="opened.kind"
          class="max-w-2xl"
        />
      </template>
      <template #menu="{ row }">
        <RowMenu
          v-if="menuItems(row).length"
          :items="menuItems(row)"
          :label="t('LISTING.ROW_MENU', { name: nameOf(row) })"
          @select="onMenu($event, row)"
        />
      </template>
    </ListingTable>
  </div>
</template>

<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { formatCallDuration } from 'dashboard/composables/useWhatsappVoiceCall';
import { useLocale } from 'shared/composables/useLocale';

import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import ChannelIcon from 'dashboard/components-next/icon/ChannelIcon.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import CallCaptures from 'dashboard/components-next/message/bubbles/CallCaptures.vue';
import RowMenu from 'dashboard/components-next/listing/RowMenu.vue';
import { groupCallsByDay, relativeDay } from '../callDays';
import { CALL_SITUATION_STYLES } from '../callSituation';
import CallLogCaptures from './CallLogCaptures.vue';

// The calls on a phone: one short card each, in days. Who and when on the first line,
// how it ended on the second, the inbox and the agent on the third. The number of the
// contact stays in the contact, so the only number of a card is the one of the call.
const props = defineProps({
  calls: { type: Array, required: true },
  // In days only when the list is in the order of the time.
  inDays: { type: Boolean, default: true },
  isOpen: { type: Function, required: true },
  openedKind: { type: String, default: '' },
  rowName: { type: Function, required: true },
  rowRoute: { type: Function, required: true },
  kindOf: { type: Function, required: true },
  kindIcons: { type: Object, required: true },
  menuItems: { type: Function, required: true },
});

const emit = defineEmits(['open', 'menu', 'go']);

const { t } = useI18n();
const { can } = usePolicy();
const { resolvedLocale } = useLocale();

const format = options => date =>
  new Intl.DateTimeFormat(resolvedLocale.value, {
    calendar: 'gregory',
    ...options,
  }).format(date);
const timeOf = computed(() => format({ timeStyle: 'short' }));
const dayAndTimeOf = computed(() =>
  format({ day: 'numeric', month: 'short', hour: 'numeric', minute: '2-digit' })
);
const dayOf = computed(() => format({ day: 'numeric', month: 'short' }));
const dayInYearOf = computed(() =>
  format({ day: 'numeric', month: 'short', year: 'numeric' })
);

const dayLabel = date => {
  const relative = relativeDay(date);
  if (relative === 'TODAY') return t('CALL_LOG.DAYS.TODAY');
  if (relative === 'YESTERDAY') return t('CALL_LOG.DAYS.YESTERDAY');
  const sameYear = date.getFullYear() === new Date().getFullYear();
  return sameYear ? dayOf.value(date) : dayInYearOf.value(date);
};

const days = computed(() => {
  if (!props.inDays) return [{ key: 'all', label: '', calls: props.calls }];
  return groupCallsByDay(props.calls).map(day => ({
    ...day,
    label: dayLabel(day.date),
  }));
});

const dateOf = call => new Date(call.created_at * 1000);
const whenOf = call =>
  props.inDays ? timeOf.value(dateOf(call)) : dayAndTimeOf.value(dateOf(call));

const hasCaptures = ({ recording, transcript }) =>
  can('call_recording') && (recording || transcript);

// The whole card opens the conversation, except over something that has its own click.
const openCard = (event, call) => {
  if (event.target.closest('a, button, input, label, [data-keep-row]')) return;
  if (window.getSelection()?.toString()) return;
  const address = props.rowRoute(call);
  if (address) emit('go', address);
};
</script>

<template>
  <div data-testid="call-log-cards">
    <section v-for="day in days" :key="day.key">
      <h2
        v-if="day.label"
        class="sticky top-0 z-[1] m-0 py-1.5 text-xs font-medium bg-n-surface-1 text-n-slate-11"
        data-testid="call-log-day"
      >
        {{ day.label }}
      </h2>
      <ul
        class="m-0 list-none divide-y divide-n-weak"
        :aria-label="day.label || t('CALL_LOG.CAPTION')"
      >
        <li
          v-for="call in day.calls"
          :key="call.id"
          class="flex items-start gap-2.5 py-2.5"
          :class="{ 'cursor-pointer': rowRoute(call) }"
          :data-testid="`call-log-card-${call.id}`"
          @click="openCard($event, call)"
        >
          <span class="relative shrink-0 mt-0.5">
            <Avatar
              :name="call.contact?.name || ''"
              :src="call.contact?.thumbnail"
              :size="36"
              hide-offline-status
            />
            <span
              class="absolute flex items-center justify-center rounded-full -bottom-1 -end-1.5 size-4 ring-2 ring-n-surface-1 bg-n-solid-3 text-n-slate-12"
              :title="t(`CALL_LOG.KINDS.${kindOf(call)}`)"
            >
              <Icon :icon="kindIcons[kindOf(call)]" class="size-2.5" />
              <span class="sr-only">
                {{ t(`CALL_LOG.KINDS.${kindOf(call)}`) }}
              </span>
            </span>
          </span>
          <div class="flex flex-col flex-1 min-w-0 gap-0.5">
            <p class="flex items-baseline gap-2 m-0">
              <!-- A number in place of the name is lighter, to fit beside the time. -->
              <span
                class="flex-1 min-w-0 text-sm [overflow-wrap:anywhere] text-n-slate-12"
                :class="
                  call.contact?.name
                    ? 'font-semibold'
                    : 'font-medium tabular-nums'
                "
              >
                {{ rowName(call) }}
              </span>
              <span
                class="text-xs shrink-0 tabular-nums text-n-slate-11 whitespace-nowrap"
              >
                <time :datetime="dateOf(call).toISOString()">
                  {{ whenOf(call) }}
                </time>
                <span class="ms-1.5 text-n-slate-10">
                  {{ t('CALL_LOG.ROW.NUMBER', { number: call.display_id }) }}
                </span>
              </span>
            </p>
            <p
              class="flex flex-wrap items-center m-0 text-sm gap-x-1.5 text-n-slate-11"
            >
              <span
                class="inline-flex items-center gap-1 font-medium"
                :class="CALL_SITUATION_STYLES[call.situation].text"
              >
                <Icon
                  :icon="CALL_SITUATION_STYLES[call.situation].icon"
                  class="size-3.5 shrink-0"
                />
                {{ t(`CALL_LOG.SITUATIONS.${call.situation.toUpperCase()}`) }}
              </span>
              <template v-if="call.duration_seconds !== null">
                <span aria-hidden="true">·</span>
                <span class="tabular-nums">
                  <span class="sr-only">
                    {{ t('CALL_LOG.COLUMNS.DURATION') }}
                  </span>
                  {{ formatCallDuration(call.duration_seconds) }}
                </span>
              </template>
            </p>
            <p
              v-if="call.inbox || call.agent || call.menu_choice"
              class="flex flex-wrap items-center m-0 text-xs gap-x-3 gap-y-0.5 text-n-slate-11"
            >
              <span
                v-if="call.inbox"
                class="inline-flex items-center min-w-0 gap-1"
              >
                <ChannelIcon :inbox="call.inbox" class="size-3.5 shrink-0" />
                <span class="sr-only">
                  {{ t(`CALL_LOG.CHANNELS.${call.source.toUpperCase()}`) }}
                </span>
                <span class="min-w-0 [overflow-wrap:anywhere]">
                  {{ call.inbox.name }}
                </span>
              </span>
              <span
                v-if="call.agent"
                class="inline-flex items-center min-w-0 gap-1"
                :title="t('CALL_LOG.ROW.AGENT', { name: call.agent.name })"
              >
                <Icon icon="i-lucide-headset" class="size-3.5 shrink-0" />
                <span class="sr-only">
                  {{ t('CALL_LOG.ROW.AGENT', { name: call.agent.name }) }}
                </span>
                <span
                  class="min-w-0 [overflow-wrap:anywhere]"
                  aria-hidden="true"
                >
                  {{ call.agent.name }}
                </span>
              </span>
              <span
                v-if="call.menu_choice"
                class="inline-flex items-center min-w-0 gap-1"
                data-test-id="call-log-menu-choice"
              >
                <Icon icon="i-lucide-list-tree" class="size-3.5 shrink-0" />
                <span class="min-w-0 [overflow-wrap:anywhere]">
                  {{ t('CALL_MENUS.CALL.CHOSE', { choice: call.menu_choice }) }}
                </span>
              </span>
            </p>
            <CallLogCaptures
              v-if="hasCaptures(call)"
              :call="call"
              :is-open="isOpen(call)"
              class="mt-1"
              @open="emit('open', call, $event)"
            />
            <div v-if="isOpen(call)" class="mt-1" data-keep-row>
              <CallCaptures
                :call-id="call.call_id"
                :number="call.display_id"
                :source="call.source"
                :recording="call.recording"
                :transcript="call.transcript"
                :parts="call.recording_parts || 1"
                :open="openedKind"
              />
            </div>
          </div>
          <div class="-mt-1 shrink-0 -me-1" data-keep-row>
            <RowMenu
              v-if="menuItems(call).length"
              :items="menuItems(call)"
              :label="t('LISTING.ROW_MENU', { name: rowName(call) })"
              @select="emit('menu', $event, call)"
            />
          </div>
        </li>
      </ul>
    </section>
  </div>
</template>

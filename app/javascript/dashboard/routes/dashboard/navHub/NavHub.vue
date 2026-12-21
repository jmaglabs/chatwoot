<script setup>
// "See all in ..." page of a sidebar group: every screen of the group as a
// card (title + one line on what it is for), split by sections. Cards the
// user cannot open are hidden with the same rule the sidebar uses.
import { computed, ref, watch } from 'vue';
import { RouterLink, useRoute, useRouter } from 'vue-router';
import { useI18n } from 'vue-i18n';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { useAccount } from 'dashboard/composables/useAccount';
import { useMapGetter } from 'dashboard/composables/store';
import CrmAiAuditAPI from 'dashboard/api/crmAiAudit';
import Icon from 'next/icon/Icon.vue';
import CrmPageLayout from '../crm/components/CrmPageLayout.vue';
import { hubSections, isNavHub } from 'dashboard/helper/navigationHubs';
import { INBOX_TYPES } from 'dashboard/helper/inbox';

const route = useRoute();
const router = useRouter();
const { t } = useI18n();
const { shouldShow } = usePolicy();
const { accountScopedRoute } = useAccount();
const currentRole = useMapGetter('getCurrentRole');
const inboxes = useMapGetter('inboxes/getInboxes');

const hub = computed(() =>
  isNavHub(route.params.hub) ? route.params.hub : 'crm'
);
const hubKey = computed(() => hub.value.toUpperCase());

const targetOf = item => accountScopedRoute(item.route, {}, item.query);

const linkOf = item =>
  item.href
    ? { href: item.href, target: '_blank', rel: 'noopener' }
    : { to: targetOf(item) };

// Same rule as the sidebar: an attendant gets the audit card only when the
// administrator shares the summary. Asked only on the AI group; a failure
// just hides the card.
const auditShared = ref(false);
watch(
  [hub, currentRole],
  async ([name, role]) => {
    auditShared.value = false;
    if (name !== 'ai' || role !== 'agent') return;
    try {
      const { data } = await CrmAiAuditAPI.mySummary({ check: true });
      auditShared.value = Boolean(data?.shared);
    } catch (error) {
      auditShared.value = false;
    }
  },
  { immediate: true }
);

// Same rule as the sidebar: the Discador only with a Twilio voice inbox.
const hasTwilioVoiceInboxes = computed(() =>
  inboxes.value.some(inbox => inbox.channel_type === INBOX_TYPES.TWILIO_VOICE)
);

const canOpen = item => {
  if (item.href) return true;
  if (
    item.agentsWhenShared &&
    currentRole.value !== 'administrator' &&
    !(currentRole.value === 'agent' && auditShared.value)
  ) {
    return false;
  }
  if (item.needsTwilioVoice && !hasTwilioVoiceInboxes.value) return false;
  if (!router.hasRoute(item.route)) return false;
  const { meta = {} } = router.resolve(targetOf(item));
  return shouldShow(
    meta.featureFlag || '',
    meta.permissions || [],
    meta.installationTypes || []
  );
};

// A card that an attendant opens on another tab, with its own title (the
// audit summary of Uso e auditoria da IA).
const cardOf = item =>
  item.agent && currentRole.value !== 'administrator'
    ? { ...item, ...item.agent }
    : item;

const sections = computed(() =>
  hubSections(hub.value, canOpen).map(({ section, items }) => ({
    section,
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    label: t(`NAV_HUB.SECTIONS.${section}`),
    items: items.map(cardOf).map(item => ({
      ...item,
      id: item.key,
      link: linkOf(item),
      // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
      title: t(`NAV_HUB.ITEMS.${item.key}.TITLE`),
      // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
      description: t(`NAV_HUB.ITEMS.${item.key}.DESCRIPTION`),
    })),
  }))
);

// Someone who opens the address of a group with no screen for them (e.g. an
// agent on /hub/ai) reads why, with a way back, instead of a bare title.
const homeRoute = computed(() => accountScopedRoute('home'));
</script>

<template>
  <!-- eslint-disable @intlify/vue-i18n/no-dynamic-keys -->
  <CrmPageLayout
    :title="t(`NAV_HUB.${hubKey}.TITLE`)"
    :description="t(`NAV_HUB.${hubKey}.DESCRIPTION`)"
  >
    <!-- eslint-enable @intlify/vue-i18n/no-dynamic-keys -->
    <div
      v-if="!sections.length"
      class="flex flex-col items-start gap-3 p-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-container bg-n-card"
      data-hub-empty
    >
      <p class="m-0 text-sm text-n-slate-12">
        {{ t('NAV_HUB.EMPTY.TEXT') }}
      </p>
      <RouterLink
        :to="homeRoute"
        class="text-sm font-medium text-n-brand hover:underline"
      >
        {{ t('NAV_HUB.EMPTY.BACK') }}
      </RouterLink>
    </div>
    <section
      v-for="group in sections"
      :key="group.section"
      class="flex flex-col gap-3"
      :data-hub-section="group.section"
    >
      <h2
        class="m-0 text-xs font-medium tracking-wide uppercase text-n-slate-10"
      >
        {{ group.label }}
      </h2>
      <ul class="grid gap-3 p-0 m-0 list-none sm:grid-cols-2 lg:grid-cols-3">
        <li v-for="item in group.items" :key="item.id" class="flex min-w-0">
          <component
            :is="item.href ? 'a' : RouterLink"
            v-bind="item.link"
            class="flex flex-1 gap-3 min-w-0 p-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-container bg-n-card hover:bg-n-alpha-1 focus-visible:outline-n-brand"
          >
            <Icon
              :icon="item.icon"
              class="flex-shrink-0 mt-0.5 size-4 text-n-slate-11"
            />
            <span class="flex flex-col gap-1 min-w-0">
              <span
                class="flex items-center gap-1.5 text-sm font-medium text-n-slate-12"
              >
                {{ item.title }}
                <Icon
                  v-if="item.href"
                  icon="i-lucide-external-link"
                  class="flex-shrink-0 size-3.5 text-n-slate-10"
                />
              </span>
              <span class="text-sm text-n-slate-11">
                {{ item.description }}
              </span>
            </span>
          </component>
        </li>
      </ul>
    </section>
  </CrmPageLayout>
</template>

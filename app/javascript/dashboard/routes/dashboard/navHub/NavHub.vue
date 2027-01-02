<script setup>
// "See all" page of a sidebar area: every screen of the area as a
// card (title + one line on what it is for), split by sections. Cards the
// user cannot open are hidden with the same rule the sidebar uses. The one of
// the social networks is the home of the Social media system: there the
// overview comes first, with the screens as compact shortcuts inside it.
import { computed, ref, watch } from 'vue';
import { RouterLink, useRoute } from 'vue-router';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { useRouteAccess } from 'dashboard/composables/useRouteAccess';
import { useMapGetter } from 'dashboard/composables/store';
import CrmAiAuditAPI from 'dashboard/api/crmAiAudit';
import Icon from 'next/icon/Icon.vue';
import CrmPageLayout from '../crm/components/CrmPageLayout.vue';
import SocialOverview from '../social/overview/SocialOverview.vue';
import { hubSections, isNavHub } from 'dashboard/helper/navigationHubs';
import { useTwilioDialer } from 'dashboard/composables/useTwilioDialer';
import { useSocialAccess } from 'dashboard/composables/useSocialAccess';
import { useSystems } from 'dashboard/composables/useSystems';
import { SYSTEMS, SYSTEM_CHOOSER_ROUTE } from 'dashboard/helper/systems';

const route = useRoute();
const { t } = useI18n();
const { opens } = useRouteAccess();
const { accountScopedRoute } = useAccount();
const currentRole = useMapGetter('getCurrentRole');
const { canOpenDialer, openDialer } = useTwilioDialer();
const { hasSocialInbox } = useSocialAccess();
const hasGoogleProfile = useMapGetter('googleBusinessReviews/isAvailable');
const { canSwitch } = useSystems();

const hub = computed(() =>
  isNavHub(route.params.hub) ? route.params.hub : 'crm'
);
const hubKey = computed(() => hub.value.toUpperCase());

const targetOf = item =>
  accountScopedRoute(item.route, item.params || {}, item.query);

// What the card is: a window (button), an address outside the app or a page.
const cardElement = item => {
  if (item.opensDialer)
    return {
      is: 'button',
      attributes: {
        type: 'button',
        'aria-haspopup': 'dialog',
        onClick: () => openDialer(),
      },
    };
  if (item.href)
    return {
      is: 'a',
      attributes: { href: item.href, target: '_blank', rel: 'noopener' },
    };
  return { is: RouterLink, attributes: { to: targetOf(item) } };
};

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

const canOpen = item => {
  if (item.href) return true;
  if (
    item.agentsWhenShared &&
    currentRole.value !== 'administrator' &&
    !(currentRole.value === 'agent' && auditShared.value)
  ) {
    return false;
  }
  if (item.opensDialer && !canOpenDialer.value) return false;
  if (item.needsSocialInbox && !hasSocialInbox.value) return false;
  if (item.needsGoogleProfile && !hasGoogleProfile.value) return false;
  return opens(targetOf(item));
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
      element: cardElement(item),
      // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
      title: t(`NAV_HUB.ITEMS.${item.key}.TITLE`),
      // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
      description: t(`NAV_HUB.ITEMS.${item.key}.DESCRIPTION`),
    })),
  }))
);

// The home of the Social media system, for who has some screen of it: the
// overview first, and every screen one tap away, as before.
const isSocialHome = computed(
  () => hub.value === SYSTEMS.SOCIAL && sections.value.length > 0
);
const shortcuts = computed(() => sections.value.flatMap(group => group.items));
// Everywhere else, the screens as cards by section.
const groups = computed(() => (isSocialHome.value ? [] : sections.value));
const description = computed(() =>
  isSocialHome.value
    ? t('SOCIAL_OVERVIEW.DESCRIPTION')
    : // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
      t(`NAV_HUB.${hubKey.value}.DESCRIPTION`)
);

// Someone who opens the address of a group with no screen for them (e.g. an
// agent on /hub/ai) reads why, with a way back, instead of a bare title. On
// the home of the Social media system the way is to connect a network (who
// can) or to pick another system (who has one).
const emptyState = computed(() => {
  if (hub.value !== SYSTEMS.SOCIAL) {
    return {
      text: t('NAV_HUB.EMPTY.TEXT'),
      links: [
        {
          key: 'home',
          to: accountScopedRoute('home'),
          label: t('NAV_HUB.EMPTY.BACK'),
        },
      ],
    };
  }
  const isAdmin = currentRole.value === 'administrator';
  return {
    text: isAdmin
      ? t('ACCOUNT_SYSTEMS.SOCIAL_HOME.EMPTY_ADMIN')
      : t('ACCOUNT_SYSTEMS.SOCIAL_HOME.EMPTY'),
    links: [
      isAdmin && {
        key: 'connect',
        to: accountScopedRoute('settings_inbox_new'),
        label: t('ACCOUNT_SYSTEMS.SOCIAL_HOME.CONNECT'),
      },
      canSwitch.value && {
        key: 'switch',
        to: accountScopedRoute(SYSTEM_CHOOSER_ROUTE),
        label: t('ACCOUNT_SYSTEMS.SOCIAL_HOME.SWITCH'),
      },
    ].filter(Boolean),
  };
});
</script>

<template>
  <!-- eslint-disable @intlify/vue-i18n/no-dynamic-keys -->
  <CrmPageLayout
    :title="t(`NAV_HUB.${hubKey}.TITLE`)"
    :description="description"
  >
    <!-- eslint-enable @intlify/vue-i18n/no-dynamic-keys -->
    <div
      v-if="!sections.length"
      class="flex flex-col items-start gap-3 p-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-container bg-n-card"
      data-hub-empty
    >
      <p class="m-0 text-sm text-n-slate-12">
        {{ emptyState.text }}
      </p>
      <RouterLink
        v-for="link in emptyState.links"
        :key="link.key"
        :to="link.to"
        class="text-sm font-medium text-n-brand hover:underline"
        :data-hub-empty-link="link.key"
      >
        {{ link.label }}
      </RouterLink>
    </div>
    <SocialOverview v-else-if="isSocialHome">
      <section class="flex flex-col min-w-0 gap-3" data-hub-shortcuts>
        <h2
          class="m-0 text-xs font-medium tracking-wide uppercase text-n-slate-10"
        >
          {{ t('SOCIAL_OVERVIEW.AREAS') }}
        </h2>
        <ul
          class="grid grid-cols-2 gap-2 p-0 m-0 list-none sm:grid-cols-3 lg:grid-cols-5"
        >
          <li v-for="item in shortcuts" :key="item.id" class="flex min-w-0">
            <component
              :is="item.element.is"
              v-bind="item.element.attributes"
              :title="item.description"
              class="flex items-center flex-1 min-w-0 gap-2 px-3 py-2 text-start rounded-lg outline outline-1 -outline-offset-1 outline-n-container bg-n-card hover:bg-n-alpha-1 focus-visible:outline-n-brand"
            >
              <Icon
                :icon="item.icon"
                class="flex-shrink-0 size-4 text-n-slate-11"
              />
              <span
                class="min-w-0 text-sm font-medium break-words text-n-slate-12"
              >
                {{ item.title }}
              </span>
            </component>
          </li>
        </ul>
      </section>
    </SocialOverview>
    <section
      v-for="group in groups"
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
            :is="item.element.is"
            v-bind="item.element.attributes"
            class="flex flex-1 gap-3 min-w-0 p-4 text-start rounded-xl outline outline-1 -outline-offset-1 outline-n-container bg-n-card hover:bg-n-alpha-1 focus-visible:outline-n-brand"
          >
            <Icon
              :icon="item.icon"
              class="flex-shrink-0 mt-0.5 size-4 text-n-slate-11"
            />
            <span class="flex flex-col gap-1 min-w-0">
              <span
                class="flex items-center gap-1.5 text-sm font-medium text-n-slate-12"
              >
                <span class="min-w-0 break-words">{{ item.title }}</span>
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

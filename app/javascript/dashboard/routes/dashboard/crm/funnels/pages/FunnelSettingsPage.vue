<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAccount } from 'dashboard/composables/useAccount';
import CrmFunnelsAPI from 'dashboard/api/crmFunnels';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import TabBar from 'dashboard/components-next/tabbar/TabBar.vue';
import AutomationsSection from '../components/settings/AutomationsSection.vue';
import GeneralSection from '../components/settings/GeneralSection.vue';
import InboxesSection from '../components/settings/InboxesSection.vue';
import MembersSection from '../components/settings/MembersSection.vue';
import RoutesSection from '../components/settings/RoutesSection.vue';
import StagesSection from '../components/settings/StagesSection.vue';
import { ROUTES, SETTINGS_SECTIONS } from '../helpers/constants';

// Settings of one funnel (administrators). The open section is kept in the
// address so the stage screens can come back to it.
const { t } = useI18n();
const router = useRouter();
const { route, accountScopedRoute } = useAccount();

const SECTION_COMPONENTS = {
  general: GeneralSection,
  stages: StagesSection,
  members: MembersSection,
  inboxes: InboxesSection,
  automations: AutomationsSection,
  routes: RoutesSection,
};

const funnel = ref(null);
const isLoading = ref(false);
const hasError = ref(false);
let loadCount = 0;

const funnelId = computed(() => Number(route.params.funnelId));

const section = computed(() =>
  SETTINGS_SECTIONS.includes(route.query.section)
    ? route.query.section
    : SETTINGS_SECTIONS[0]
);

const sectionTitles = () => ({
  general: t('CRM_FUNNELS.SETTINGS.GENERAL.TITLE'),
  stages: t('CRM_FUNNELS.SETTINGS.STAGES.TITLE'),
  members: t('CRM_FUNNELS.SETTINGS.MEMBERS.TITLE'),
  inboxes: t('CRM_FUNNELS.SETTINGS.INBOXES.TITLE'),
  automations: t('CRM_FUNNELS.SETTINGS.AUTOMATIONS.TITLE'),
  routes: t('CRM_FUNNELS.SETTINGS.ROUTES.TITLE'),
});

const tabs = computed(() => {
  const titles = sectionTitles();
  return SETTINGS_SECTIONS.map(key => ({ key, label: titles[key] }));
});

const activeTabIndex = computed(() => SETTINGS_SECTIONS.indexOf(section.value));

const onTabChanged = tab => {
  router.replace({
    name: route.name,
    params: route.params,
    query: { ...route.query, section: tab.key },
  });
};

const load = async () => {
  loadCount += 1;
  const current = loadCount;
  isLoading.value = true;
  hasError.value = false;
  try {
    const { data } = await CrmFunnelsAPI.show(funnelId.value);
    if (current === loadCount) funnel.value = data;
  } catch (error) {
    if (current === loadCount) {
      funnel.value = null;
      hasError.value = true;
    }
  } finally {
    if (current === loadCount) isLoading.value = false;
  }
};

const onUpdated = data => {
  funnel.value = { ...funnel.value, ...data };
};

watch(funnelId, value => value && load(), { immediate: true });
</script>

<template>
  <main class="flex flex-col flex-1 h-full min-w-0 overflow-y-auto">
    <div class="flex flex-col w-full max-w-3xl gap-6 px-6 py-5 mx-auto">
      <div>
        <Button
          :label="t('CRM_FUNNELS.SETTINGS.BACK_TO_BOARD')"
          icon="i-lucide-arrow-left"
          size="sm"
          color="slate"
          variant="ghost"
          type="button"
          @click="
            router.push(
              accountScopedRoute(ROUTES.BOARD, { funnelId: funnelId })
            )
          "
        />
      </div>

      <div v-if="isLoading && !funnel" class="flex justify-center py-10">
        <Spinner />
      </div>
      <div
        v-else-if="hasError"
        class="flex flex-col items-center gap-3 py-10 text-center"
      >
        <p role="alert" class="text-sm text-n-ruby-11 mb-0">
          {{ t('CRM_FUNNELS.SETTINGS.LOAD_ERROR') }}
        </p>
        <Button
          :label="t('CRM_FUNNELS.RETRY')"
          size="sm"
          color="slate"
          variant="faded"
          type="button"
          @click="load"
        />
      </div>
      <template v-else-if="funnel">
        <header class="flex flex-col gap-1">
          <h1 class="text-xl font-medium text-n-slate-12 mb-0">
            {{ t('CRM_FUNNELS.SETTINGS.TITLE') }}
          </h1>
          <p class="text-sm text-n-slate-11 mb-0">{{ funnel.name }}</p>
        </header>
        <TabBar
          :tabs="tabs"
          :initial-active-tab="activeTabIndex"
          @tab-changed="onTabChanged"
        />
        <component
          :is="SECTION_COMPONENTS[section]"
          :key="`${funnel.id}-${section}`"
          :funnel="funnel"
          @updated="onUpdated"
        />
      </template>
    </div>
  </main>
</template>

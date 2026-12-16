<script setup>
import { computed, nextTick, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import CrmFunnelsAPI from 'dashboard/api/crmFunnels';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import AutomationsSection from '../components/settings/AutomationsSection.vue';
import DangerZoneSection from '../components/settings/DangerZoneSection.vue';
import GeneralSection from '../components/settings/GeneralSection.vue';
import InboxesSection from '../components/settings/InboxesSection.vue';
import MembersSection from '../components/settings/MembersSection.vue';
import RoutesSection from '../components/settings/RoutesSection.vue';
import StagesSection from '../components/settings/StagesSection.vue';
import { ROUTES, SETTINGS_SECTIONS } from '../helpers/constants';

// Settings of one funnel (administrators) on a single scrolling page, with
// the sections stacked. Each section saves on its own. Old links with
// ?section=<key> scroll to that section.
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
  danger: DangerZoneSection,
};

const sectionTitles = computed(() => ({
  general: t('CRM_FUNNELS.SETTINGS.GENERAL.TITLE'),
  stages: t('CRM_FUNNELS.SETTINGS.STAGES.TITLE'),
  members: t('CRM_FUNNELS.SETTINGS.MEMBERS.TITLE'),
  inboxes: t('CRM_FUNNELS.SETTINGS.INBOXES.TITLE'),
  automations: t('CRM_FUNNELS.SETTINGS.AUTOMATIONS.TITLE'),
  routes: t('CRM_FUNNELS.SETTINGS.ROUTES.TITLE'),
  danger: t('CRM_FUNNELS.SETTINGS.DANGER_ZONE'),
}));

const funnel = ref(null);
const isLoading = ref(false);
const hasError = ref(false);
let loadCount = 0;

const funnelId = computed(() => Number(route.params.funnelId));

const targetSection = computed(() =>
  SETTINGS_SECTIONS.includes(route.query.section) ? route.query.section : null
);

const sectionDomId = key => `crm-funnel-settings-${key}`;

const scrollToTarget = async () => {
  if (!targetSection.value || !funnel.value) return;
  await nextTick();
  const element = document.getElementById(sectionDomId(targetSection.value));
  element?.scrollIntoView?.({ block: 'start' });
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
  if (current === loadCount) scrollToTarget();
};

const onUpdated = data => {
  funnel.value = { ...funnel.value, ...data };
};

const copyId = async () => {
  try {
    await copyTextToClipboard(String(funnel.value.id));
    useAlert(t('CRM_FUNNELS.SETTINGS.ID_COPIED'));
  } catch (error) {
    useAlert(t('CRM_FUNNELS.GENERIC_ERROR'));
  }
};

const backToBoard = () =>
  router.push(accountScopedRoute(ROUTES.BOARD, { funnelId: funnelId.value }));

watch(funnelId, value => value && load(), { immediate: true });
watch(targetSection, scrollToTarget);
</script>

<template>
  <main
    class="flex flex-col flex-1 h-full min-w-0 overflow-y-auto bg-n-surface-1"
  >
    <div
      class="flex flex-col w-full max-w-5xl gap-6 px-4 pt-4 pb-8 mx-auto sm:px-6"
    >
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
        <header class="flex flex-wrap items-center gap-2">
          <Button
            :aria-label="t('CRM_FUNNELS.SETTINGS.BACK_TO_BOARD')"
            :title="t('CRM_FUNNELS.SETTINGS.BACK_TO_BOARD')"
            icon="i-lucide-arrow-left"
            size="sm"
            color="slate"
            variant="ghost"
            type="button"
            @click="backToBoard"
          />
          <h1
            class="flex-1 min-w-0 text-heading-1 truncate text-n-slate-12 mb-0"
          >
            {{ funnel.name }}
          </h1>
          <button
            type="button"
            class="flex items-center gap-1 px-2 py-1 text-xs rounded-md text-n-slate-11 bg-n-alpha-2 hover:bg-n-alpha-3"
            :title="t('CRM_FUNNELS.SETTINGS.COPY_ID')"
            @click="copyId"
          >
            {{ t('CRM_FUNNELS.SETTINGS.ID', { id: funnel.id }) }}
            <span class="i-lucide-copy size-3.5" aria-hidden="true" />
          </button>
        </header>

        <section
          v-for="(key, index) in SETTINGS_SECTIONS"
          :id="sectionDomId(key)"
          :key="key"
          class="flex flex-col gap-4 scroll-mt-4"
          :class="{ 'pt-6 border-t border-n-weak': index > 0 }"
          :aria-labelledby="`${sectionDomId(key)}-title`"
          :data-section="key"
        >
          <h2
            :id="`${sectionDomId(key)}-title`"
            class="text-base font-medium text-n-slate-12 mb-0"
          >
            {{ sectionTitles[key] }}
          </h2>
          <component
            :is="SECTION_COMPONENTS[key]"
            :key="`${funnel.id}-${key}`"
            :funnel="funnel"
            @updated="onUpdated"
          />
        </section>
      </template>
    </div>
  </main>
</template>

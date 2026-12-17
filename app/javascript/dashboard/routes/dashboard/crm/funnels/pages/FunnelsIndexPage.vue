<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAccount } from 'dashboard/composables/useAccount';
import { useMapGetter } from 'dashboard/composables/store';
import CrmFunnelsAPI from 'dashboard/api/crmFunnels';
import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import CrmPageLayout from '../../components/CrmPageLayout.vue';
import { ROUTES } from '../helpers/constants';

// Sidebar "Funis": the funnels this user can see, with stages and cards. A
// click opens that funnel's board; it never jumps to a board on its own.
// Without funnels, administrators create one and agents ask to be added.
const { t } = useI18n();
const router = useRouter();
const { accountScopedRoute } = useAccount();
const currentRole = useMapGetter('getCurrentRole');

const isAdmin = computed(() => currentRole.value === 'administrator');
const funnels = ref([]);
const isLoading = ref(true);
const hasError = ref(false);

const load = async () => {
  isLoading.value = true;
  hasError.value = false;
  try {
    const { data } = await CrmFunnelsAPI.get();
    funnels.value = data.payload || [];
  } catch (error) {
    hasError.value = true;
  } finally {
    isLoading.value = false;
  }
};

const plural = value => [{ count: value || 0 }, value || 0];

const createFunnel = () => router.push(accountScopedRoute(ROUTES.NEW));

onMounted(load);
</script>

<template>
  <CrmPageLayout
    :title="t('CRM_FUNNELS.INDEX.TITLE')"
    :description="t('CRM_FUNNELS.INDEX.DESCRIPTION')"
  >
    <template v-if="isAdmin" #actions>
      <Button
        :label="t('CRM_FUNNELS.INDEX.MANAGE')"
        icon="i-lucide-settings-2"
        size="sm"
        color="slate"
        variant="faded"
        type="button"
        @click="router.push(accountScopedRoute(ROUTES.MANAGE))"
      />
      <Button
        :label="t('CRM_FUNNELS.INDEX.CREATE')"
        icon="i-lucide-plus"
        size="sm"
        type="button"
        data-funnel-create
        @click="createFunnel"
      />
    </template>

    <div v-if="isLoading" class="flex justify-center py-10">
      <Spinner />
    </div>
    <div
      v-else-if="hasError"
      class="flex flex-col items-center gap-3 py-10 text-center"
    >
      <p role="alert" class="text-sm text-n-ruby-11 mb-0">
        {{ t('CRM_FUNNELS.INDEX.LOAD_ERROR') }}
      </p>
      <Button
        :label="t('CRM_FUNNELS.RETRY')"
        color="slate"
        variant="faded"
        size="sm"
        type="button"
        @click="load"
      />
    </div>
    <section
      v-else-if="!funnels.length"
      data-funnels-empty
      class="flex flex-col items-center max-w-md gap-3 py-10 mx-auto text-center"
    >
      <span
        class="flex items-center justify-center rounded-full size-12 bg-n-alpha-2"
      >
        <Icon icon="i-lucide-square-kanban" class="size-6 text-n-slate-11" />
      </span>
      <template v-if="isAdmin">
        <h2 class="text-lg font-medium text-n-slate-12 mb-0">
          {{ t('CRM_FUNNELS.INDEX.EMPTY_ADMIN_TITLE') }}
        </h2>
        <p class="text-sm text-n-slate-11 mb-0">
          {{ t('CRM_FUNNELS.INDEX.EMPTY_ADMIN_DESCRIPTION') }}
        </p>
      </template>
      <template v-else>
        <h2 class="text-lg font-medium text-n-slate-12 mb-0">
          {{ t('CRM_FUNNELS.INDEX.EMPTY_AGENT_TITLE') }}
        </h2>
        <p class="text-sm text-n-slate-11 mb-0">
          {{ t('CRM_FUNNELS.INDEX.EMPTY_AGENT_DESCRIPTION') }}
        </p>
      </template>
    </section>
    <ul
      v-else
      class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
    >
      <li
        v-for="funnel in funnels"
        :key="funnel.id"
        class="flex items-center gap-2 pe-2"
        :data-funnel-id="funnel.id"
      >
        <RouterLink
          :to="accountScopedRoute(ROUTES.BOARD, { funnelId: funnel.id })"
          class="flex items-center flex-1 min-w-0 gap-3 px-4 py-3 rounded-xl group hover:bg-n-alpha-1"
          data-funnel-open
        >
          <Icon
            icon="i-lucide-square-kanban"
            class="flex-shrink-0 size-5 text-n-slate-11"
          />
          <span class="flex flex-col flex-1 min-w-0 gap-1">
            <span
              class="text-sm font-medium break-words text-n-slate-12 group-hover:underline"
            >
              {{ funnel.name }}
            </span>
            <span
              v-if="funnel.description"
              class="text-sm break-words text-n-slate-11"
            >
              {{ funnel.description }}
            </span>
            <span
              class="flex flex-wrap items-center text-xs gap-x-3 gap-y-1 text-n-slate-11"
            >
              <span data-funnel-stages>
                {{
                  t(
                    'CRM_FUNNELS.INDEX.STAGES_COUNT',
                    ...plural(funnel.stages?.length)
                  )
                }}
              </span>
              <span data-funnel-cards>
                {{
                  t(
                    'CRM_FUNNELS.INDEX.CARDS_COUNT',
                    ...plural(funnel.tasks_count)
                  )
                }}
              </span>
              <span data-funnel-open-cards>
                {{
                  t(
                    'CRM_FUNNELS.INDEX.OPEN_CARDS_COUNT',
                    ...plural(funnel.open_tasks_count)
                  )
                }}
              </span>
            </span>
          </span>
          <Icon
            icon="i-lucide-chevron-right"
            class="flex-shrink-0 size-4 text-n-slate-10 rtl:rotate-180"
          />
        </RouterLink>
        <RouterLink
          v-if="isAdmin"
          :to="accountScopedRoute(ROUTES.SETTINGS, { funnelId: funnel.id })"
          :title="t('CRM_FUNNELS.INDEX.SETTINGS')"
          :aria-label="t('CRM_FUNNELS.INDEX.SETTINGS')"
          class="flex items-center justify-center flex-shrink-0 rounded-md size-8 text-n-slate-11 hover:bg-n-alpha-2 hover:text-n-slate-12"
          data-funnel-settings
        >
          <Icon icon="i-lucide-settings-2" class="size-4" />
        </RouterLink>
      </li>
    </ul>
  </CrmPageLayout>
</template>

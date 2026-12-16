<script setup>
import { onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAccount } from 'dashboard/composables/useAccount';
import CrmFunnelsAPI from 'dashboard/api/crmFunnels';
import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import { ROUTES } from '../helpers/constants';

// List of the funnels of the account (administrators). It only lists: each
// funnel opens its own settings screen.
const { t } = useI18n();
const router = useRouter();
const { accountScopedRoute } = useAccount();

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

const membersText = funnel =>
  funnel.member_ids?.length
    ? t(
        'CRM_FUNNELS.MANAGE.MEMBERS_COUNT',
        { count: funnel.member_ids.length },
        funnel.member_ids.length
      )
    : t('CRM_FUNNELS.MANAGE.NO_MEMBERS');

onMounted(load);
</script>

<template>
  <main class="flex flex-col flex-1 h-full min-w-0 overflow-y-auto">
    <div class="flex flex-col w-full max-w-4xl gap-6 px-6 py-5 mx-auto">
      <header class="flex flex-wrap items-start gap-3">
        <div class="flex flex-col min-w-0 gap-1">
          <h1 class="text-xl font-medium text-n-slate-12 mb-0">
            {{ t('CRM_FUNNELS.MANAGE.TITLE') }}
          </h1>
          <p class="text-sm text-n-slate-11 mb-0">
            {{ t('CRM_FUNNELS.MANAGE.DESCRIPTION') }}
          </p>
        </div>
        <div class="flex flex-wrap items-center gap-2 ms-auto">
          <Button
            :label="t('CRM_LEADS.RULES.LINK')"
            icon="i-lucide-user-star"
            size="sm"
            color="slate"
            variant="faded"
            type="button"
            @click="router.push(accountScopedRoute(ROUTES.LEAD_RULES))"
          />
          <Button
            :label="t('CRM_LEAD_SOURCES.MANAGE_LINK')"
            icon="i-lucide-inbox"
            size="sm"
            color="slate"
            variant="faded"
            type="button"
            @click="router.push(accountScopedRoute(ROUTES.LEAD_SOURCES))"
          />
          <Button
            :label="t('CRM_FUNNELS.MANAGE.CREATE')"
            icon="i-lucide-plus"
            size="sm"
            type="button"
            @click="router.push(accountScopedRoute(ROUTES.NEW))"
          />
        </div>
      </header>

      <div v-if="isLoading" class="flex justify-center py-10">
        <Spinner />
      </div>
      <div
        v-else-if="hasError"
        class="flex flex-col items-center gap-3 py-10 text-center"
      >
        <p role="alert" class="text-sm text-n-ruby-11 mb-0">
          {{ t('CRM_FUNNELS.MANAGE.LOAD_ERROR') }}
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
      <p
        v-else-if="!funnels.length"
        class="py-10 text-sm text-center text-n-slate-11 mb-0"
      >
        {{ t('CRM_FUNNELS.MANAGE.EMPTY') }}
      </p>
      <ul
        v-else
        class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
      >
        <li
          v-for="funnel in funnels"
          :key="funnel.id"
          class="flex items-center gap-3 px-4 py-3"
        >
          <RouterLink
            :to="accountScopedRoute(ROUTES.SETTINGS, { funnelId: funnel.id })"
            class="flex flex-col flex-1 min-w-0 gap-1 rounded-md group"
            :title="t('CRM_FUNNELS.MANAGE.SETTINGS')"
          >
            <span
              class="text-sm font-medium truncate text-n-slate-12 group-hover:underline"
            >
              {{ funnel.name }}
            </span>
            <span
              v-if="funnel.description"
              class="text-sm truncate text-n-slate-11"
            >
              {{ funnel.description }}
            </span>
            <span
              class="flex flex-wrap items-center text-xs gap-x-3 gap-y-1 text-n-slate-11"
            >
              <span>
                {{
                  t(
                    'CRM_FUNNELS.MANAGE.STAGES_COUNT',
                    { count: funnel.stages?.length || 0 },
                    funnel.stages?.length || 0
                  )
                }}
              </span>
              <span>
                {{
                  t(
                    'CRM_FUNNELS.MANAGE.OPEN_TASKS_COUNT',
                    { count: funnel.open_tasks_count || 0 },
                    funnel.open_tasks_count || 0
                  )
                }}
              </span>
              <span>{{ membersText(funnel) }}</span>
            </span>
          </RouterLink>
          <RouterLink
            :to="accountScopedRoute(ROUTES.BOARD, { funnelId: funnel.id })"
            class="inline-flex items-center flex-shrink-0 gap-1 px-2 py-1 text-sm rounded-md text-n-slate-12 hover:bg-n-alpha-2"
          >
            <Icon icon="i-lucide-square-kanban" class="size-4" />
            {{ t('CRM_FUNNELS.MANAGE.OPEN_BOARD') }}
          </RouterLink>
          <Icon
            icon="i-lucide-chevron-right"
            class="flex-shrink-0 size-4 text-n-slate-10 rtl:rotate-180"
          />
        </li>
      </ul>
    </div>
  </main>
</template>

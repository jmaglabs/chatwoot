<script setup>
import { onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAccount } from 'dashboard/composables/useAccount';
import CrmLeadSourcesAPI from 'dashboard/api/crmLeadSources';
import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import { useFunnelFormat } from '../composables/useFunnelFormat';
import { ROUTES } from '../helpers/constants';

// Lead sources of the account (administrators). Each one opens its own screen.
const { t } = useI18n();
const router = useRouter();
const { accountScopedRoute } = useAccount();
const { dateTime } = useFunnelFormat();

const sources = ref([]);
const isLoading = ref(true);
const hasError = ref(false);

const load = async () => {
  isLoading.value = true;
  hasError.value = false;
  try {
    const { data } = await CrmLeadSourcesAPI.get();
    sources.value = data.payload || [];
  } catch (error) {
    hasError.value = true;
  } finally {
    isLoading.value = false;
  }
};

const receivedText = source =>
  source.last_received_at
    ? t('CRM_LEAD_SOURCES.LIST.LAST_RECEIVED', {
        date: dateTime(source.last_received_at),
      })
    : t('CRM_LEAD_SOURCES.LIST.NEVER_RECEIVED');

onMounted(load);
</script>

<template>
  <main class="flex flex-col flex-1 h-full min-w-0 overflow-y-auto">
    <div class="flex flex-col w-full max-w-4xl gap-6 px-6 py-5 mx-auto">
      <div>
        <Button
          :label="t('CRM_LEAD_SOURCES.LIST.BACK')"
          icon="i-lucide-arrow-left"
          size="sm"
          color="slate"
          variant="ghost"
          type="button"
          @click="router.push(accountScopedRoute(ROUTES.MANAGE))"
        />
      </div>

      <header class="flex flex-wrap items-start gap-3">
        <div class="flex flex-col min-w-0 gap-1">
          <h1 class="text-xl font-medium text-n-slate-12 mb-0">
            {{ t('CRM_LEAD_SOURCES.LIST.TITLE') }}
          </h1>
          <p class="text-sm text-n-slate-11 mb-0">
            {{ t('CRM_LEAD_SOURCES.LIST.DESCRIPTION') }}
          </p>
        </div>
        <Button
          :label="t('CRM_LEAD_SOURCES.LIST.CREATE')"
          icon="i-lucide-plus"
          size="sm"
          type="button"
          class="ms-auto"
          @click="router.push(accountScopedRoute(ROUTES.LEAD_SOURCE_NEW))"
        />
      </header>

      <div v-if="isLoading" class="flex justify-center py-10">
        <Spinner />
      </div>
      <div
        v-else-if="hasError"
        class="flex flex-col items-center gap-3 py-10 text-center"
      >
        <p role="alert" class="text-sm text-n-ruby-11 mb-0">
          {{ t('CRM_LEAD_SOURCES.LIST.LOAD_ERROR') }}
        </p>
        <Button
          :label="t('CRM_LEAD_SOURCES.RETRY')"
          size="sm"
          color="slate"
          variant="faded"
          type="button"
          @click="load"
        />
      </div>
      <p
        v-else-if="!sources.length"
        class="py-10 text-sm text-center text-n-slate-11 mb-0"
      >
        {{ t('CRM_LEAD_SOURCES.LIST.EMPTY') }}
      </p>
      <ul
        v-else
        class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
      >
        <li v-for="source in sources" :key="source.id">
          <RouterLink
            :to="
              accountScopedRoute(ROUTES.LEAD_SOURCE, { sourceId: source.id })
            "
            class="flex items-center gap-3 px-4 py-3 group"
          >
            <span class="flex flex-col flex-1 min-w-0 gap-1">
              <span class="flex items-center min-w-0 gap-2">
                <span
                  class="text-sm font-medium truncate text-n-slate-12 group-hover:underline"
                >
                  {{ source.name }}
                </span>
                <span
                  class="flex-shrink-0 px-2 py-0.5 text-xs font-medium rounded-md"
                  :class="
                    source.active
                      ? 'bg-n-teal-3 text-n-teal-11'
                      : 'bg-n-alpha-2 text-n-slate-11'
                  "
                  :data-active="source.active"
                >
                  {{
                    source.active
                      ? t('CRM_LEAD_SOURCES.LIST.ACTIVE')
                      : t('CRM_LEAD_SOURCES.LIST.INACTIVE')
                  }}
                </span>
              </span>
              <span class="text-sm truncate text-n-slate-11">
                {{
                  t('CRM_LEAD_SOURCES.LIST.DESTINATION', {
                    funnel: source.funnel_name,
                    stage:
                      source.stage_name ||
                      t('CRM_LEAD_SOURCES.LIST.FIRST_STAGE'),
                  })
                }}
              </span>
              <span
                class="flex flex-wrap items-center text-xs gap-x-3 gap-y-1 text-n-slate-11"
              >
                <span>
                  {{
                    t(
                      'CRM_LEAD_SOURCES.LIST.RECEIVED_COUNT',
                      { count: source.received_count || 0 },
                      source.received_count || 0
                    )
                  }}
                </span>
                <span>{{ receivedText(source) }}</span>
              </span>
            </span>
            <Icon
              icon="i-lucide-chevron-right"
              class="flex-shrink-0 size-4 text-n-slate-10 rtl:rotate-180"
            />
          </RouterLink>
        </li>
      </ul>
    </div>
  </main>
</template>

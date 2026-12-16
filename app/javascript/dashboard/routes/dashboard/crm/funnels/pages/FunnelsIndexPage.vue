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
import { ROUTES } from '../helpers/constants';
import { getLastFunnelId, pickFunnel } from '../helpers/funnels';

// Opens the last board used (or the first one). Without boards, explains what
// to do: administrators create one, agents ask to be added.
const { t } = useI18n();
const router = useRouter();
const { accountId, accountScopedRoute } = useAccount();
const currentRole = useMapGetter('getCurrentRole');

const isAdmin = computed(() => currentRole.value === 'administrator');
const isLoading = ref(true);
const hasError = ref(false);
const isEmpty = ref(false);

const load = async () => {
  isLoading.value = true;
  hasError.value = false;
  try {
    const { data } = await CrmFunnelsAPI.get();
    const funnel = pickFunnel(
      data.payload || [],
      getLastFunnelId(accountId.value)
    );
    if (funnel) {
      await router.replace(
        accountScopedRoute(ROUTES.BOARD, { funnelId: funnel.id })
      );
      return;
    }
    isEmpty.value = true;
  } catch (error) {
    hasError.value = true;
  } finally {
    isLoading.value = false;
  }
};

onMounted(load);
</script>

<template>
  <main
    class="flex flex-col items-center justify-center flex-1 min-w-0 gap-4 p-6 overflow-auto bg-n-background"
  >
    <Spinner v-if="isLoading" />
    <template v-else-if="hasError">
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
    </template>
    <section
      v-else-if="isEmpty"
      class="flex flex-col items-center max-w-md gap-3 text-center"
    >
      <span
        class="flex items-center justify-center rounded-full size-12 bg-n-alpha-2"
      >
        <Icon icon="i-lucide-square-kanban" class="size-6 text-n-slate-11" />
      </span>
      <template v-if="isAdmin">
        <h1 class="text-lg font-medium text-n-slate-12 mb-0">
          {{ t('CRM_FUNNELS.INDEX.EMPTY_ADMIN_TITLE') }}
        </h1>
        <p class="text-sm text-n-slate-11 mb-0">
          {{ t('CRM_FUNNELS.INDEX.EMPTY_ADMIN_DESCRIPTION') }}
        </p>
        <Button
          :label="t('CRM_FUNNELS.INDEX.CREATE')"
          icon="i-lucide-plus"
          size="sm"
          type="button"
          @click="router.push(accountScopedRoute(ROUTES.NEW))"
        />
      </template>
      <template v-else>
        <h1 class="text-lg font-medium text-n-slate-12 mb-0">
          {{ t('CRM_FUNNELS.INDEX.EMPTY_AGENT_TITLE') }}
        </h1>
        <p class="text-sm text-n-slate-11 mb-0">
          {{ t('CRM_FUNNELS.INDEX.EMPTY_AGENT_DESCRIPTION') }}
        </p>
      </template>
    </section>
  </main>
</template>

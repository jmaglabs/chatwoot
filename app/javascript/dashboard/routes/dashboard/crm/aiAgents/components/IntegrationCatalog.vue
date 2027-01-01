<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import {
  CATEGORIES,
  SERVICES,
  connectionsOf,
  serviceText,
} from '../integrationCatalog';

// The services of the catalog by category, each with what the account already
// connected and which agents use it.
const props = defineProps({
  tools: { type: Array, required: true },
  // The account reached its limit of tools.
  isFull: { type: Boolean, default: false },
});

const emit = defineEmits(['connect']);

const { t } = useI18n();

const connections = computed(() => connectionsOf(props.tools));
const categories = CATEGORIES.map(id => ({
  id,
  services: SERVICES.filter(service => service.category === id),
}));

const usedBy = key => {
  const names = connections.value[key].agents.map(agent => agent.name);
  return names.length
    ? t('CRM_AI_CATALOG.USED_BY', { names: names.join(', ') })
    : t('CRM_AI_CATALOG.NOBODY');
};
</script>

<template>
  <section
    class="flex flex-col min-w-0 gap-4"
    data-testid="integration-catalog"
  >
    <div class="flex flex-col min-w-0 gap-1">
      <h2 class="mb-0 text-heading-3 text-n-slate-12">
        {{ t('CRM_AI_CATALOG.TITLE') }}
      </h2>
      <p class="mb-0 text-sm break-words text-n-slate-11">
        {{ t('CRM_AI_CATALOG.HELP') }}
      </p>
    </div>
    <div
      v-for="category in categories"
      :key="category.id"
      class="flex flex-col min-w-0 gap-2"
    >
      <h3 class="mb-0 text-sm font-medium text-n-slate-12">
        {{ t(`CRM_AI_CATALOG.CATEGORIES.${category.id.toUpperCase()}`) }}
      </h3>
      <ul
        class="grid grid-cols-1 gap-3 p-0 m-0 list-none sm:grid-cols-2 lg:grid-cols-3"
      >
        <li
          v-for="service in category.services"
          :key="service.key"
          class="flex flex-col min-w-0 gap-2 p-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak bg-n-solid-1"
          :data-testid="`catalog-${service.key}`"
        >
          <div class="flex flex-wrap items-center gap-2">
            <h4 class="mb-0 text-sm font-medium break-words text-n-slate-12">
              {{ service.name }}
            </h4>
            <span
              v-if="connections[service.key]"
              class="px-2 py-0.5 text-xs rounded-full bg-n-teal-3 text-n-teal-11"
              data-testid="catalog-connected"
            >
              {{ t('CRM_AI_CATALOG.CONNECTED') }}
            </span>
          </div>
          <p class="mb-0 text-sm break-words text-n-slate-11">
            {{ serviceText(t, service, 'ABOUT') }}
          </p>
          <p
            v-if="connections[service.key]"
            class="mb-0 text-xs break-words text-n-slate-11"
            data-testid="catalog-agents"
          >
            {{ usedBy(service.key) }}
          </p>
          <Button
            v-else
            class="self-start mt-auto"
            data-testid="catalog-connect"
            :label="t('CRM_AI_CATALOG.CONNECT')"
            :aria-label="
              t('CRM_AI_CATALOG.CONNECT_NAME', { name: service.name })
            "
            icon="i-lucide-plug"
            variant="faded"
            size="sm"
            type="button"
            :disabled="isFull"
            @click="emit('connect', service.key)"
          />
        </li>
      </ul>
    </div>
    <p class="mb-0 text-xs break-words text-n-slate-11">
      {{ t('CRM_AI_CATALOG.LIMITS') }}
    </p>
  </section>
</template>

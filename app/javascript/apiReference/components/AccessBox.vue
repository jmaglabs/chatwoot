<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import accountModules from 'dashboard/i18n/locale/pt_BR/accountModules.json';

const props = defineProps({
  operation: { type: Object, required: true },
});

const MODULES = accountModules.ACCOUNT_MODULES.NAMES;

const { t } = useI18n();

const people = computed(() => {
  const { access, adminOnly } = props.operation;
  if (!access.length) return [t('API_REFERENCE.WHO.PUBLIC')];
  return access.map(kind =>
    t(`API_REFERENCE.WHO.${kind === 'USER' && adminOnly ? 'ADMIN' : kind}`)
  );
});
</script>

<template>
  <div class="flex flex-wrap items-center gap-2 text-xs">
    <span class="text-n-slate-11">{{ t('API_REFERENCE.WHO.TITLE') }}</span>
    <span
      v-for="person in people"
      :key="person"
      class="inline-flex items-center gap-1 px-2 h-6 rounded-md bg-n-alpha-2 text-n-slate-12"
    >
      <span class="i-lucide-key-round size-3" />
      {{ person }}
    </span>
    <span
      v-if="operation.module"
      class="inline-flex items-center px-2 h-6 rounded-md bg-n-alpha-2 text-n-slate-12"
    >
      {{
        t('API_REFERENCE.WHO.MODULE', {
          name: MODULES[operation.module] || operation.module,
        })
      }}
    </span>
  </div>
</template>

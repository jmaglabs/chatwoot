<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import MarkdownText from './MarkdownText.vue';
import { childrenOf, schemaOf, typesOf } from '../helpers/openapi';

// Fields of an object, or the parameters of a route (`fields` already has them).
const props = defineProps({
  doc: { type: Object, required: true },
  schema: { type: Object, default: null },
  fields: { type: Array, default: null },
  showRequired: { type: Boolean, default: false },
});

const { t } = useI18n();
const opened = ref(new Set());

const FORMATS = ['date', 'date-time', 'binary'];

const typeLabel = (type, format) =>
  t(`API_REFERENCE.TYPES.${FORMATS.includes(format) ? format : type}`);

const typeName = schema => {
  const names = typesOf(schema)
    .filter(type => type !== 'null')
    .map(type => {
      if (type !== 'array') return typeLabel(type, schema.format);
      const items = schemaOf(props.doc, schema.items || {});
      return t('API_REFERENCE.TYPES.LIST_OF', {
        type: typeLabel(typesOf(items)[0] || 'any', items.format),
      });
    });
  if (!names.length) names.push(t('API_REFERENCE.TYPES.any'));
  if (typesOf(schema).includes('null'))
    names.push(t('API_REFERENCE.TYPES.null'));
  return names.join(t('API_REFERENCE.TYPES.OR'));
};

const enumOf = schema =>
  (schema.enum || schemaOf(props.doc, schema.items || {}).enum || []).filter(
    value => value !== null
  );

const rows = computed(() =>
  (props.fields || childrenOf(props.doc, props.schema)).map(
    ({ name, field, required, description }) => {
      const schema = schemaOf(props.doc, field);
      return {
        name,
        required,
        schema,
        description: description || schema.description || '',
        type: typeName(schema),
        values: enumOf(schema),
        hasChildren: childrenOf(props.doc, schema).length > 0,
      };
    }
  )
);

const toggle = name => {
  const next = new Set(opened.value);
  if (!next.delete(name)) next.add(name);
  opened.value = next;
};
</script>

<template>
  <ul class="m-0 p-0 list-none divide-y divide-n-weak">
    <li v-for="row in rows" :key="row.name" class="py-3 min-w-0">
      <div class="flex flex-wrap items-baseline gap-x-2 gap-y-1">
        <code
          class="font-mono text-[13px] font-semibold break-all text-n-slate-12"
        >
          {{ row.name }}
        </code>
        <span class="text-xs text-n-slate-11">{{ row.type }}</span>
        <span
          v-if="showRequired && row.required"
          class="text-xs font-medium text-n-ruby-11"
        >
          {{ t('API_REFERENCE.PARAMETERS.REQUIRED') }}
        </span>
      </div>
      <MarkdownText
        v-if="row.description"
        :text="row.description"
        class="mt-1 text-n-slate-11"
      />
      <p
        v-if="row.values.length"
        class="flex flex-wrap items-center gap-1 mt-1.5 mb-0 text-xs text-n-slate-11"
      >
        {{ t('API_REFERENCE.PARAMETERS.VALUES') }}
        <code
          v-for="value in row.values"
          :key="value"
          class="px-1.5 py-0.5 rounded font-mono text-[11px] bg-n-alpha-2 text-n-slate-12"
        >
          {{ value }}
        </code>
      </p>
      <template v-if="row.hasChildren">
        <button
          type="button"
          class="flex items-center gap-1 mt-2 px-2 h-7 -ms-2 text-xs font-medium rounded-md text-n-blue-11 hover:bg-n-alpha-2"
          :aria-expanded="opened.has(row.name)"
          @click="toggle(row.name)"
        >
          <span
            class="size-3.5 transition-transform i-lucide-chevron-right"
            :class="opened.has(row.name) && 'rotate-90'"
          />
          {{
            opened.has(row.name)
              ? t('API_REFERENCE.PARAMETERS.HIDE')
              : t('API_REFERENCE.PARAMETERS.SHOW')
          }}
        </button>
        <div
          v-if="opened.has(row.name)"
          class="mt-1 ps-3 border-s border-n-weak"
        >
          <SchemaFields
            :doc="doc"
            :schema="row.schema"
            :show-required="showRequired"
          />
        </div>
      </template>
    </li>
  </ul>
</template>

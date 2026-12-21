<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { parseAPIErrorResponse } from 'dashboard/store/utils/api';
import WhatsappTemplatesAPI from 'dashboard/api/whatsappTemplates';
import FlowActionDialog from '../../whatsappFlows/components/FlowActionDialog.vue';
import { cloudInboxOf, formatTemplateLanguage } from '../templateUtils';

const emit = defineEmits(['deleted']);
const { t } = useI18n();

const dialogRef = ref(null);
const template = ref(null);
const isDeleting = ref(false);

const texts = computed(() => ({
  title: t('WHATSAPP_TEMPLATE_MGMT.DELETE.TITLE', {
    name: template.value?.name,
  }),
  lines: [
    t('WHATSAPP_TEMPLATE_MGMT.DELETE.SCOPE', {
      language: formatTemplateLanguage(template.value?.language),
    }),
    t('WHATSAPP_TEMPLATE_MGMT.DELETE.IN_USE'),
    t('WHATSAPP_TEMPLATE_MGMT.DELETE.NAME_BLOCKED'),
  ],
  confirm: t('WHATSAPP_TEMPLATE_MGMT.DELETE.CONFIRM'),
}));

const open = target => {
  template.value = target;
  dialogRef.value?.open();
};

const confirmDelete = async () => {
  if (isDeleting.value) return;

  isDeleting.value = true;
  try {
    await WhatsappTemplatesAPI.deleteTemplate(
      cloudInboxOf(template.value).id,
      template.value.id
    );
    useAlert(t('WHATSAPP_TEMPLATE_MGMT.DELETE.SUCCESS'));
    dialogRef.value?.close();
    emit('deleted', template.value);
  } catch (error) {
    const message = parseAPIErrorResponse(error);
    useAlert(
      error?.response && typeof message === 'string'
        ? message
        : t('WHATSAPP_TEMPLATE_MGMT.DELETE.ERROR')
    );
  } finally {
    isDeleting.value = false;
  }
};

defineExpose({ open });
</script>

<template>
  <FlowActionDialog
    ref="dialogRef"
    :texts="texts"
    :is-loading="isDeleting"
    @confirm="confirmDelete"
  />
</template>

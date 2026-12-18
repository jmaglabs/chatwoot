import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import WhatsappFlowsAPI from 'dashboard/api/whatsappFlows';
import { alertFlowError, deleteTextsFor } from './helpers';

// Publish, deprecate and delete of one Flow, each after a confirmation dialog
// (publish and deprecate cannot be undone on Meta). Used by the list rows and
// by the Flow view. Bind `confirmDialog` to a <FlowActionDialog> and call
// `runAction` on its confirm.
const ACTIONS = {
  publish: {
    prefix: 'PUBLISH',
    call: flow => WhatsappFlowsAPI.publish(flow.inbox_id, flow.id),
  },
  deprecate: {
    prefix: 'DEPRECATE',
    call: flow => WhatsappFlowsAPI.deprecate(flow.inbox_id, flow.id),
  },
  delete: {
    prefix: 'DELETE',
    call: flow =>
      WhatsappFlowsAPI.deleteFlow(flow.inbox_id, flow.id, flow.status),
  },
};

export function useFlowActions({ onSaved, onDeleted }) {
  const { t } = useI18n();
  const confirmDialog = ref(null);
  const pendingAction = ref(null);
  const pendingFlow = ref(null);
  const isActing = ref(false);

  // Lead rules turned on that use this Flow: deleting it turns them off.
  const activeLeadRuleNames = computed(() =>
    (pendingFlow.value?.lead_rules || [])
      .filter(rule => rule.active)
      .map(rule => rule.name)
  );

  // What happens on Meta, what happens here and the rules turned off.
  const deleteTexts = computed(() => {
    const kind = deleteTextsFor(pendingFlow.value?.status);
    const lines = [
      t(`WHATSAPP_FLOWS.ACTIONS.DELETE_META.${kind}`),
      t(`WHATSAPP_FLOWS.ACTIONS.DELETE_HERE.${kind}`),
    ];
    if (activeLeadRuleNames.value.length) {
      lines.push(
        t('WHATSAPP_FLOWS.ACTIONS.DELETE_RULES', {
          names: activeLeadRuleNames.value.join(', '),
        })
      );
    }
    return {
      title: t('WHATSAPP_FLOWS.ACTIONS.DELETE_TITLE', {
        name: pendingFlow.value?.name,
      }),
      lines,
      confirm: t(`WHATSAPP_FLOWS.ACTIONS.DELETE_CONFIRM.${kind}`),
    };
  });

  const pendingTexts = computed(() => {
    const prefix = ACTIONS[pendingAction.value]?.prefix;
    if (!prefix) return { title: '', lines: [], confirm: '' };
    if (prefix === 'DELETE') return deleteTexts.value;
    return {
      title: t(`WHATSAPP_FLOWS.ACTIONS.${prefix}_TITLE`),
      lines: [t(`WHATSAPP_FLOWS.ACTIONS.${prefix}_BODY`)],
      confirm: t(`WHATSAPP_FLOWS.ACTIONS.${prefix}_CONFIRM`),
    };
  });

  const successText = (action, data) => {
    const turnedOff = action === 'delete' ? data?.deactivated_lead_rules : [];
    if (turnedOff?.length) {
      return t('WHATSAPP_FLOWS.ACTIONS.DELETE_SUCCESS_RULES', {
        names: turnedOff.join(', '),
      });
    }
    return t(`WHATSAPP_FLOWS.ACTIONS.${ACTIONS[action].prefix}_SUCCESS`);
  };

  const askAction = (action, flow) => {
    pendingAction.value = action;
    pendingFlow.value = flow;
    confirmDialog.value?.open();
  };

  const runAction = async () => {
    const action = pendingAction.value;
    const flow = pendingFlow.value;
    if (!ACTIONS[action] || !flow) return;
    isActing.value = true;
    try {
      const { data } = await ACTIONS[action].call(flow);
      useAlert(successText(action, data));
      confirmDialog.value?.close();
      if (action === 'delete') onDeleted?.(flow);
      else onSaved?.(data);
    } catch (error) {
      // Nothing changed here (the Flow stays); a refused token links to the inbox.
      // Published or deprecated meanwhile: the question was about another
      // status, so it closes and the list shows the new one.
      const { error_kind: kind, flow: current } = error?.response?.data || {};
      if (kind === 'status_changed') {
        confirmDialog.value?.close();
        if (current) onSaved?.(current);
      }
      alertFlowError(
        error,
        t('WHATSAPP_FLOWS.ACTIONS.ERROR'),
        t('WHATSAPP_FLOWS.META_TOKEN.ACTION')
      );
    } finally {
      isActing.value = false;
    }
  };

  return { confirmDialog, isActing, pendingTexts, askAction, runAction };
}

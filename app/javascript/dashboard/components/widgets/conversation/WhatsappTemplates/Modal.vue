<script>
import TemplateList from 'dashboard/components-next/whatsapp/templatePicker/TemplateList.vue';
import TemplateTitle from 'dashboard/components-next/whatsapp/templatePicker/TemplateTitle.vue';
import WhatsAppTemplateReply from './WhatsAppTemplateReply.vue';

// Whole screen on a phone; on a computer the height is fixed, so the window
// does not jump while the person searches.
const WINDOW_CLASSES = [
  '!flex flex-col !overflow-hidden',
  'sm:!w-[60rem] sm:!h-[min(46rem,90dvh)]',
  'max-sm:!w-full max-sm:!max-w-full max-sm:!h-full max-sm:!rounded-none',
].join(' ');

export default {
  components: {
    TemplateList,
    TemplateTitle,
    WhatsAppTemplateReply,
  },
  props: {
    show: {
      type: Boolean,
      default: false,
    },
    inboxId: {
      type: Number,
      default: undefined,
    },
    sendRenderedContent: {
      type: Boolean,
      default: false,
    },
    requestContactInfoOnly: {
      type: Boolean,
      default: false,
    },
    flowOnly: {
      type: Boolean,
      default: false,
    },
  },
  emits: ['onSend', 'cancel', 'update:show'],
  data() {
    return {
      selectedWaTemplate: null,
    };
  },
  computed: {
    localShow: {
      get() {
        return this.show;
      },
      set(value) {
        this.$emit('update:show', value);
      },
    },
  },
  watch: {
    // Always opens on the list: on the last template, an Enter would send it
    // again, maybe to another person.
    show() {
      this.selectedWaTemplate = null;
    },
    inboxId() {
      this.selectedWaTemplate = null;
    },
    requestContactInfoOnly() {
      this.selectedWaTemplate = null;
    },
    flowOnly() {
      this.selectedWaTemplate = null;
    },
  },
  created() {
    this.windowClasses = WINDOW_CLASSES;
  },
  methods: {
    pickTemplate(template) {
      this.pickedCard = document.activeElement;
      this.selectedWaTemplate = template;
    },
    // The list stayed as it was, so the person goes back to the same card.
    onResetTemplate() {
      this.selectedWaTemplate = null;
      this.$nextTick(() => this.pickedCard?.focus?.());
    },
    onSendMessage(message) {
      this.$emit('onSend', message);
    },
    onClose() {
      this.$emit('cancel');
    },
  },
};
</script>

<template>
  <woot-modal
    v-model:show="localShow"
    :on-close="onClose"
    :size="windowClasses"
  >
    <div
      role="dialog"
      aria-modal="true"
      :aria-label="$t('WHATSAPP_TEMPLATES.MODAL.TITLE')"
      class="flex flex-col flex-1 min-h-0"
    >
      <header class="px-4 pt-5 pb-4 sm:px-6 pe-14 sm:pe-14 shrink-0">
        <TemplateTitle
          v-if="selectedWaTemplate"
          :template="selectedWaTemplate"
        />
        <template v-else>
          <h2 class="mb-1 text-base font-medium leading-6 text-n-slate-12">
            {{ $t('WHATSAPP_TEMPLATES.MODAL.TITLE') }}
          </h2>
          <p class="mb-0 text-sm text-n-slate-11">
            {{ $t('WHATSAPP_TEMPLATES.MODAL.SUBTITLE') }}
          </p>
        </template>
      </header>
      <TemplateList
        v-show="!selectedWaTemplate"
        class="flex-1"
        :inbox-id="inboxId"
        :request-contact-info-only="requestContactInfoOnly"
        :flow-only="flowOnly"
        wide
        @select="pickTemplate"
      />
      <WhatsAppTemplateReply
        v-if="selectedWaTemplate"
        class="flex-1"
        :template="selectedWaTemplate"
        :send-rendered-content="sendRenderedContent"
        @reset-template="onResetTemplate"
        @send-message="onSendMessage"
      />
    </div>
  </woot-modal>
</template>

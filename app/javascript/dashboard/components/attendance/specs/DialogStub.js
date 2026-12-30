// The native <dialog> does not open in jsdom: same props, slots and events.
export default {
  name: 'Dialog',
  props: [
    'title',
    'description',
    'confirmButtonLabel',
    'cancelButtonLabel',
    'showConfirmButton',
    'disableConfirmButton',
    'disableClose',
    'isLoading',
    'type',
  ],
  emits: ['confirm', 'close'],
  data: () => ({ isOpen: false }),
  methods: {
    open() {
      this.isOpen = true;
    },
    close() {
      this.isOpen = false;
      this.$emit('close');
    },
  },
  template: `
    <section v-if="isOpen" role="dialog">
      <h3>{{ title }}</h3>
      <p>{{ description }}</p>
      <slot />
      <slot name="footer">
        <button data-testid="confirm" :disabled="disableConfirmButton" @click="$emit('confirm')">{{ confirmButtonLabel }}</button>
      </slot>
    </section>`,
};

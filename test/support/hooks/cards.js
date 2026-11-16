// The test Cards component's hook: its default export is the hook object.
import { announce } from "/macaw_component/client.js"

const Cards = {
  mounted() {
    announce(this.el, { name: "opened", text: "Cards" })
  }
}

export default Cards

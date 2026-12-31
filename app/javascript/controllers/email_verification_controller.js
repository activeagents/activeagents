import { Controller } from "@hotwired/stimulus"
import { createConsumer } from "@rails/actioncable"

// Email Verification Controller
// Subscribes to ActionCable to detect when email is verified
// and automatically redirects user to complete profile page
export default class extends Controller {
  static values = { userId: Number }

  connect() {
    if (!this.userIdValue) {
      console.warn("[EmailVerification] No user ID provided")
      return
    }

    this.cable = createConsumer()
    this.subscription = this.cable.subscriptions.create(
      { channel: "EmailVerificationChannel" },
      {
        connected: () => {
          console.log("[EmailVerification] Connected to channel")
          // Also runs on every reconnect: a message sent while the socket
          // was down (phone in the mail app) is otherwise lost.
          this.checkStatus()
        },
        disconnected: () => {
          console.log("[EmailVerification] Disconnected from channel")
        },
        received: (data) => {
          console.log("[EmailVerification] Received:", data)
          if (data.type === "email_verified" && data.redirect_to) {
            this.handleVerified(data.redirect_to)
          }
        },
        rejected: () => {
          console.warn("[EmailVerification] Subscription rejected")
        }
      }
    )

    // Action Cable delivers the redirect the moment the email is verified in
    // another tab. These cover a suspended or blocked socket.
    this.check = () => { if (document.visibilityState === "visible") this.checkStatus() }
    document.addEventListener("visibilitychange", this.check)
    window.addEventListener("pageshow", this.check)
    this.timer = setInterval(this.check, 5000)
  }

  disconnect() {
    document.removeEventListener("visibilitychange", this.check)
    window.removeEventListener("pageshow", this.check)
    clearInterval(this.timer)
    if (this.subscription) {
      this.subscription.unsubscribe()
      this.subscription = null
    }
  }

  async checkStatus() {
    if (this.verified) return
    try {
      const response = await fetch("/verification_status", { headers: { Accept: "application/json" }, credentials: "same-origin" })
      if (!response.ok) return
      const data = await response.json()
      if (data.verified && data.redirect_to) this.handleVerified(data.redirect_to)
    } catch (error) {
      // Offline or mid-navigation; the next check will try again.
    }
  }

  handleVerified(redirectTo) {
    if (this.verified) return
    this.verified = true
    // Show a brief success message before redirecting
    const heading = this.element.querySelector("h2")
    if (heading) {
      heading.textContent = "Email verified!"
    }

    const icon = this.element.querySelector(".fa-envelope")
    if (icon) {
      icon.classList.remove("fa-envelope")
      icon.classList.add("fa-check")
    }

    // Redirect after a short delay for user feedback
    setTimeout(() => {
      window.location.href = redirectTo
    }, 1000)
  }
}

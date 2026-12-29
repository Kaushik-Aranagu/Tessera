import SwiftUI

/// The Galley's rail in the keystone slot (sheet 407), with one element per ticket for VoiceOver.
struct TicketRailKeystone: View {
    let rail: TicketRail
    let facts: RailFacts

    var body: some View {
        KeystoneStage(piece: rail, feature: LiveFeatures.ticketRail, accent: LandingAccent.kitchen,
                      bleed: EdgeInsets(top: 8, leading: 24, bottom: 60, trailing: 24))
            .overlay { spoken }
            .onChange(of: facts, initial: true) { _, now in rail.show(now) }
    }

    @ViewBuilder
    private var spoken: some View {
        if facts.tickets.isEmpty {
            Color.clear
                .accessibilityElement()
                .accessibilityLabel(RailFacts.empty)
                .allowsHitTesting(false)
        } else {
            HStack(spacing: 0) {
                ForEach(facts.tickets) { ticket in
                    Color.clear
                        .accessibilityElement()
                        .accessibilityLabel(ticket.name)
                        .accessibilityValue("\(ticket.big) \(ticket.unit), \(ticket.caption)")
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { rail.open?(ticket) }
                        .accessibilityAction(named: "Done") {
                            if ticket.tears {
                                _ = rail.tear?(ticket)
                            }
                        }
                }
            }
            .allowsHitTesting(false)
        }
    }
}

import Foundation

// Pairs a piece of equipment with activities. The model is given the
// equipment's name and the names of my activities, nothing else, and answers
// with the same data I could type by hand. Nothing is applied until I say so.

/// One way of using a piece of equipment, proposed and not yet added.
public struct ActivityProposal: Identifiable, Equatable, Sendable {
    public var id: String { activity.id }
    /// Ready to add: linked to the equipment, with its session and rules.
    public var activity: Activity
    /// The activity of mine this is one more way of doing, if any.
    public var joinGroup: String?
    /// The activity's name when it is a new one.
    public var activityName: String
    public var why: String

    /// "One more way of doing Arm strength", "A new activity: Core".
    public var placement: String {
        joinGroup == nil ? "A new activity: \(activityName)" : "One more way of doing \(activityName)"
    }
}

public enum ActivityAdvisor {
    public static let maxProposals = 3

    public static func system() -> String {
        """
        You set up a break app for someone who works at a desk. They added a piece of equipment. \
        Propose one to three short ways of using it during a work day: movement, strength, mobility or rest. \
        Each is a session of a few minutes at most, safe to do unsupervised in office clothes.
        An activity is a goal such as "Standing" or "Arm strength". An option is one way of doing it. \
        If an option belongs to one of their existing activities, use that activity's exact name. Otherwise name a new activity by its goal, not by the equipment.
        Answer with JSON only, in this shape:
        {"options":[{"name":"Kettlebell swings","activity":"Leg strength","measure":"reps","sets":3,"reps":10,"minutes":0,\
        "place":"desk","calls":"no","effort":"hard","posture":"other","moving":"half","guidance":"countdown",\
        "count":2,"period":"day","steps":["Feet shoulder-width","Hinge at the hips"],"why":"One short sentence."}]}
        measure: reps or minutes. place: desk, floor or away. calls: no, cameraOff or anyCall (can it be done in a video call). \
        effort: light, moderate or hard. posture: standing, walking or other. moving: full if the whole session is spent on the feet, else half. \
        guidance (minutes only): countdown, stepCards or breathingSquare. period: day or week. steps: at most five, a few words each.
        """
    }

    public static func userMessage(equipmentName: String, settings: AppSettings) -> String {
        let activities = settings.activityGroups.map { group in
            "- \(group.name): " + group.options.map(\.name).joined(separator: ", ")
        }
        let owned = (settings.equipment.filter(\.enabled).map(\.displayName)
                     + settings.customEquipment.filter(\.enabled).map(\.name))
            .filter { $0.caseInsensitiveCompare(equipmentName) != .orderedSame }
        return """
        New equipment: \(equipmentName)
        Other equipment they have: \(owned.isEmpty ? "none" : owned.joined(separator: ", "))
        Their activities and the options of each:
        \(activities.isEmpty ? "- none yet" : activities.joined(separator: "\n"))
        """
    }

    /// Reads the model's answer. Anything it leaves out or gets wrong costs
    /// that field, and an option without a name is dropped.
    public static func parse(_ answer: String, equipmentID: String,
                             settings: AppSettings) -> [ActivityProposal] {
        guard let object = AIClient.balancedObjects(in: answer).first,
              let json = try? JSONSerialization.jsonObject(with: Data(object.utf8)) as? [String: Any],
              let options = json["options"] as? [[String: Any]] else { return [] }
        func text(_ option: [String: Any], _ key: String) -> String {
            (option[key] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        func number(_ option: [String: Any], _ key: String) -> Int? {
            (option[key] as? Int) ?? (option[key] as? Double).map { Int($0) }
        }
        let groups = settings.activityGroups
        var proposals: [ActivityProposal] = []
        var newGroups: [String: String] = [:]
        for option in options.prefix(maxProposals) {
            let name = String(text(option, "name").prefix(60))
            guard !name.isEmpty else { continue }
            var activity = Activity.custom(name: name)
            activity.equipment = equipmentID
            activity.measure = ActivityMeasure(rawValue: text(option, "measure")) ?? .minutes
            activity.sets = number(option, "sets") ?? 1
            activity.reps = number(option, "reps") ?? 10
            activity.minutes = max(1, number(option, "minutes") ?? 5)
            activity.place = ActivityPlace(rawValue: text(option, "place")) ?? .desk
            activity.calls = CallFit(rawValue: text(option, "calls")) ?? .no
            activity.posture = Posture(rawValue: text(option, "posture")) ?? .other
            activity.moving = MovingCredit(rawValue: text(option, "moving")) ?? .half
            activity.guidance = GuidanceType(rawValue: text(option, "guidance"))
                .flatMap { Activity.minuteGuidance.contains($0) ? $0 : nil }
            switch text(option, "effort") {
            case "light": activity.effort = .light
            case "hard": activity.effort = .hard
            default: activity.effort = .moderate
            }
            activity.period = TargetPeriod(rawValue: text(option, "period")) ?? .week
            activity.count = number(option, "count") ?? 1
            activity.steps = CustomEquipment.cleaned((option["steps"] as? [String]) ?? [])
            activity = activity.clamped()

            let wanted = text(option, "activity")
            let activityName = wanted.isEmpty ? name : String(wanted.prefix(40))
            var join = groups.first { $0.name.caseInsensitiveCompare(activityName) == .orderedSame }?.id
            if join == nil {
                // Two new options under one new name are one new activity.
                let key = activityName.lowercased()
                if let first = newGroups[key] { join = nil; activity.group = first } else { newGroups[key] = activity.id }
                activity.groupName = activityName == name ? nil : activityName
            }
            proposals.append(ActivityProposal(activity: activity, joinGroup: join,
                                              activityName: join.flatMap { id in groups.first { $0.id == id }?.name }
                                                ?? activityName,
                                              why: String(text(option, "why").prefix(160))))
        }
        return proposals
    }

    /// Adds what I accepted. An option for an activity of mine takes on how
    /// often that activity is wanted.
    public static func apply(_ proposals: [ActivityProposal], to settings: inout AppSettings) {
        for proposal in proposals {
            settings.addActivity(proposal.activity)
            if let join = proposal.joinGroup {
                settings.moveActivity(proposal.activity.id, toGroup: join)
            }
        }
        settings.activities = ActivityMigration.shared(settings.activities)
    }
}

extension AIClient {
    /// Asks how a new piece of equipment could be used. Only its name and
    /// the names of my activities and equipment are sent.
    public func proposeActivities(equipmentName: String, equipmentID: String,
                                  settings: AppSettings) async throws -> [ActivityProposal] {
        let ai = settings.ai
        let key = apiKey(for: ai.provider) ?? ""
        if key.isEmpty, ai.provider != .custom { throw AIError.missingKey }
        let user = ActivityAdvisor.userMessage(equipmentName: equipmentName, settings: settings)
        let text = try await askWithHeadroomRetry(settings: ai, maxTokens: 900) { maxTokens in
            let request = try Self.buildRequest(settings: ai, apiKey: key,
                                                system: ActivityAdvisor.system(), user: user,
                                                maxTokens: maxTokens, timeout: 60)
            let (data, http) = try await self.sendWithRetry(request)
            try Self.checkHTTP(http, data: data)
            return try Self.extractText(provider: ai.provider, data: data)
        }
        let proposals = ActivityAdvisor.parse(text, equipmentID: equipmentID, settings: settings)
        guard !proposals.isEmpty else { throw AIError.empty }
        return proposals
    }
}

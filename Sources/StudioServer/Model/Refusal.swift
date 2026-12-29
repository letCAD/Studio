// Why something asked for wasn't done, in words for the person. Requests.swift gives each reason its HTTP status
struct Refusal: Error {
    enum Reason { case badRequest, notFound, notNow, impossible, busy, unavailable, broken }
    let reason: Reason
    let text: String
    init(_ reason: Reason, _ text: String) { (self.reason, self.text) = (reason, text) }
}

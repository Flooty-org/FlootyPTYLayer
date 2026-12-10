struct PTYSessionUI <: FlootyAbstract.AbstractSessionUI
    wv::Any
end

FlootyAbstract.ui_active_session_id(ui::PTYSessionUI) = ACTIVE_OWNERSHIP_ID[]

function FlootyAbstract.ui_set_active_session!(ui::PTYSessionUI, session_id::AbstractString)
    ACTIVE_OWNERSHIP_ID[] = String(session_id)
    return nothing
end

function FlootyAbstract.ui_resolve_session_id(ui::PTYSessionUI, session_id::AbstractString)
    sess = ownershipSession(String(session_id))
    sess === nothing ? "" : sessionIdFor(sess)
end

FlootyAbstract.ui_apply_ownership!(ui::PTYSessionUI, action::Symbol, session_id::AbstractString) =
    applyOwnershipAction!(action, String(session_id))

function FlootyAbstract.ui_push_assist!(ui::PTYSessionUI, session_id::AbstractString, text::AbstractString)
    sess = ownershipSession(String(session_id))
    sess === nothing && return false
    pushAssistPrompt!(sess, String(text))
    return true
end

FlootyAbstract.ui_push_pending_assist!(ui::PTYSessionUI, tab::AbstractString, text::AbstractString) = begin
    pushPendingAssist!(String(tab), String(text))
    true
end

function FlootyAbstract.ui_push_feedback!(ui::PTYSessionUI, title::AbstractString,
                                         text::AbstractString, kind::AbstractString;
                                         session_id::AbstractString = "")
    pushAgentFeedbackToWindow(ui.wv, String(title), String(text), String(kind);
                              sessionId = String(session_id))
    return nothing
end
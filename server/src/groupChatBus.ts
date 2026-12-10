import { EventEmitter } from 'node:events'
import crypto from 'node:crypto'

const bus = new EventEmitter()
bus.setMaxListeners(500)

function channel(groupId: string) {
  return `groupChat:${groupId}`
}

export type GroupChatClientMessage = {
  id: string
  group_id: string
  user_id: string
  user_name: string
  user_avatar: string
  content: string
  created_at: string
}

export function publishGroupChatMessage(groupId: string, message: GroupChatClientMessage) {
  bus.emit(channel(groupId), message)
}

export function subscribeGroupChat(groupId: string, handler: (message: GroupChatClientMessage) => void) {
  const ch = channel(groupId)
  const fn = (message: GroupChatClientMessage) => handler(message)
  bus.on(ch, fn)
  return () => {
    bus.off(ch, fn)
  }
}

// ─── Active SSE connection tracking (for instant disconnect on member removal / group delete) ───

interface ActiveConnection {
  userId: string
  close: () => void
}

const activeConnections = new Map<string, Set<ActiveConnection>>()

export function registerGroupChatConnection(groupId: string, userId: string, close: () => void): () => void {
  let set = activeConnections.get(groupId)
  if (!set) {
    set = new Set()
    activeConnections.set(groupId, set)
  }
  const entry: ActiveConnection = { userId, close }
  set.add(entry)
  return () => {
    const s = activeConnections.get(groupId)
    if (!s) return
    s.delete(entry)
    if (s.size === 0) activeConnections.delete(groupId)
  }
}

export function disconnectGroupChatUser(groupId: string, userId: string): void {
  const set = activeConnections.get(groupId)
  if (!set) return
  for (const conn of [...set]) {
    if (conn.userId === userId) {
      conn.close()
    }
  }
}

export function disconnectGroupChatRoom(groupId: string): void {
  const set = activeConnections.get(groupId)
  if (!set) return
  for (const conn of [...set]) {
    conn.close()
  }
}

// ─── Short-lived single-use SSE stream tickets (avoids long-lived auth token in URL query) ───

interface StreamTicket {
  groupId: string
  userId: string
  expiresAt: number
}

const STREAM_TICKET_TTL_MS = 30_000
const streamTickets = new Map<string, StreamTicket>()

const ticketCleanupTimer = setInterval(() => {
  const now = Date.now()
  for (const [k, v] of streamTickets) {
    if (v.expiresAt <= now) streamTickets.delete(k)
  }
}, 30_000)
ticketCleanupTimer.unref()

export function createGroupChatStreamTicket(groupId: string, userId: string): string {
  const ticket = crypto.randomBytes(32).toString('base64url')
  streamTickets.set(ticket, {
    groupId,
    userId,
    expiresAt: Date.now() + STREAM_TICKET_TTL_MS,
  })
  return ticket
}

export function consumeGroupChatStreamTicket(ticket: string): { groupId: string; userId: string } | null {
  const entry = streamTickets.get(ticket)
  if (!entry) return null
  streamTickets.delete(ticket)
  if (entry.expiresAt <= Date.now()) return null
  return { groupId: entry.groupId, userId: entry.userId }
}

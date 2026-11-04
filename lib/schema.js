// Every post is checked twice: before it is appended, and again inside
// apply() on every peer, because a modified client can append anything.

export const PERSON_STATUS = ['missing', 'safe', 'injured', 'found']
export const HELP_KINDS = ['shelter', 'food', 'water', 'medical', 'boat', 'transport', 'other']
export const HELP_STATUS = ['open', 'full', 'closed']

const MAX_TEXT = 500

// Photos live in the poster's own Hyperdrive, named by their content hash.
// Small enough that a relay phone can afford to carry every one it sees.
export const MAX_PHOTO = 256 * 1024
export const PHOTO = /^[0-9a-f]{64}\/[0-9a-f]{64}\.jpg$/

export function validate(op) {
  if (!op || typeof op !== 'object') return 'post must be an object'
  if (!Number.isSafeInteger(op.at)) return 'at must be a timestamp'

  switch (op.type) {
    case 'person':
      if (!PERSON_STATUS.includes(op.status)) return 'unknown status: ' + op.status
      if (!text(op.name, 1, 100)) return 'name is required'
      if (op.photo !== undefined && !PHOTO.test(op.photo)) return 'photo must be <drive key>/<hash>.jpg'
      return optional(op, ['place', 'note', 'contact', 'age', 'by'])
    case 'help':
      if (!HELP_KINDS.includes(op.kind)) return 'unknown help kind: ' + op.kind
      if (!text(op.place, 1, MAX_TEXT)) return 'place is required'
      return optional(op, ['title', 'note', 'contact', 'by'])
    case 'meta':
      if (!text(op.name, 1, 100)) return 'board name is required'
      return optional(op, ['area', 'by'])
    case 'update':
      if (!text(op.ref, 1, 200)) return 'ref is required'
      if (!PERSON_STATUS.includes(op.status) && !HELP_STATUS.includes(op.status)) {
        return 'unknown status: ' + op.status
      }
      return optional(op, ['note', 'by'])
    default:
      return 'unknown type: ' + op.type
  }
}

// "Obi Ada", "ada  obi" and "Adá Obi" all become "ada obi", so a safe
// report can find the missing report it answers.
export function normalizeName(name) {
  return name
    .normalize('NFKD')
    .replace(/[̀-ͯ]/g, '')
    .toLowerCase()
    .replace(/[^a-z0-9 ]/g, ' ')
    .split(' ')
    .filter(Boolean)
    .sort()
    .join(' ')
}

function text(value, min, max) {
  return typeof value === 'string' && value.length >= min && value.length <= max
}

function optional(op, fields) {
  for (const field of fields) {
    if (op[field] !== undefined && !text(String(op[field]), 0, MAX_TEXT)) {
      return field + ' is too long'
    }
  }
  return null
}

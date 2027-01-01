#!/usr/bin/env bash
# Reads and writes the Discussions of maro114510/skills, and prints GitHub's answer.
# Usage: discussion.sh search <words>                       the first 10 matches
#        discussion.sh read <number>                        its ID, title, body, state, and comments, one answer a page,
#                                                           then the replies past the first 100 of a comment, under its ID
#        discussion.sh post <Ideas|General> <title> <body-file>
#        discussion.sh comment <discussion-id> <comment-file>
#        discussion.sh rewrite <discussion-id> <body-file>  replaces the body
#        discussion.sh close <discussion-id> <RESOLVED|OUTDATED|DUPLICATE> <comment-file>
#
# - It runs only in a clone of maro114510/skills: another repository's work may be private, and a public post cannot be taken back.
# - A text comes from a file, so its quoting and newlines survive.
# - A close adds the closing comment first, and closes only when GitHub took it, so no Discussion is closed without its reason.
#
# Exit: 0 done; 2 bad usage or another repository, with nothing written; any other code is a failed gh or jq.
# shellcheck disable=SC2016 # The $ names are GraphQL's and jq's.
set -uo pipefail

usage() {
  echo "error: bad arguments; the usage is at the top of $0" >&2
  exit 2
}

repo="$(gh repo view --json nameWithOwner -q .nameWithOwner)" || exit 1
[[ "${repo}" == maro114510/skills ]] || {
  echo "error: this skill serves only maro114510/skills, and the current directory is not a clone of it" >&2
  exit 2
}

# Every page must be read before anything is decided, so a failed page prints nothing.
# gh --paginate follows the first pageInfo of an answer, so the one of the comments stands before their nodes.
read_all() {
  local pages rest comment
  pages="$(gh api graphql --paginate -F n="$1" -f query='query($n:Int!,$endCursor:String){repository(owner:"maro114510",name:"skills"){discussion(number:$n){id title body closed comments(first:100,after:$endCursor){pageInfo{hasNextPage endCursor} nodes{id url body author{login} replies(first:100){pageInfo{hasNextPage endCursor} nodes{url body author{login}}}}}}}}')" || return 1
  rest="$(printf '%s\n' "${pages}" | jq -r '.data.repository.discussion.comments.nodes[] | select(.replies.pageInfo.hasNextPage)
    | "\(.id),\(.replies.pageInfo.endCursor)"')" || return 1
  for comment in ${rest}; do
    pages+="$(gh api graphql --paginate -f c="${comment%,*}" -f endCursor="${comment#*,}" -f query='query($c:ID!,$endCursor:String){node(id:$c){... on DiscussionComment{id replies(first:100,after:$endCursor){pageInfo{hasNextPage endCursor} nodes{url body author{login}}}}}}')" || return 1
  done
  printf '%s\n' "${pages}"
}

comment() {
  gh api graphql -f d="$1" -F b=@"$2" -f query='mutation($d:ID!,$b:String!){addDiscussionComment(input:{discussionId:$d,body:$b}){comment{url}}}'
}

case "${1:-} $#" in
"search 2")
  gh api graphql -f q="repo:maro114510/skills $2" -f query='query($q:String!){search(type:DISCUSSION,query:$q,first:10){nodes{... on Discussion{number title url}}}}'
  ;;
"read 2") read_all "$2" ;;
"post 4")
  case "$2" in
  Ideas) category=DIC_kwDOR_3Rl84DKbjP ;;
  General) category=DIC_kwDOR_3Rl84DKbjN ;;
  *) usage ;;
  esac
  gh api graphql -f r=R_kgDOR_3Rlw -f c="${category}" -f t="$3" -F b=@"$4" -f query='mutation($r:ID!,$c:ID!,$t:String!,$b:String!){createDiscussion(input:{repositoryId:$r,categoryId:$c,title:$t,body:$b}){discussion{url}}}'
  ;;
"comment 3") comment "$2" "$3" ;;
"rewrite 3")
  gh api graphql -f d="$2" -F b=@"$3" -f query='mutation($d:ID!,$b:String!){updateDiscussion(input:{discussionId:$d,body:$b}){discussion{url}}}'
  ;;
"close 4")
  # GitHub would refuse a wrong reason only after the comment is public.
  [[ "$3" =~ ^(RESOLVED|OUTDATED|DUPLICATE)$ ]] || usage
  comment "$2" "$4" || exit 1
  close=(gh api graphql -f d="$2" -f r="$3" -f query='mutation($d:ID!,$r:DiscussionCloseReason!){closeDiscussion(input:{discussionId:$d,reason:$r}){discussion{url closed}}}')
  "${close[@]}" || {
    echo "error: the comment above was written, but the Discussion is still open. Closing it again here would comment twice, so run only:" >&2
    printf '%q ' "${close[@]}" >&2
    exit 1
  }
  ;;
*) usage ;;
esac

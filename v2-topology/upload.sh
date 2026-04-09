#!/bin/bash
set -e

FIREBASE_API_KEY="AIzaSyAE33P92IEoZU38JzRzp5krK3bzazq8R-g"
API_URL="https://www.perfectscrabblegames.com/api/write"
GAME_FILE="$(dirname "$0")/best-game.json"

echo "Step 1: Getting Firebase anonymous auth token..."
ID_TOKEN=$(curl -s -X POST \
  "https://identitytoolkit.googleapis.com/v1/accounts:signUp?key=${FIREBASE_API_KEY}" \
  -H "Content-Type: application/json" \
  -d '{"returnSecureToken":true}' \
  | python3 -c "import sys,json; print(json.load(sys.stdin)['idToken'])")

if [ -z "$ID_TOKEN" ]; then
  echo "Error: Failed to get auth token"
  exit 1
fi
echo "Got token."

echo "Step 2: Uploading game..."
PAYLOAD=$(python3 -c "
import json, sys
with open('$GAME_FILE') as f:
    game = json.load(f)
payload = {
    'collection': 'perfect-scrabble-games',
    'data': {
        'turns': game['turns']
    }
}
print(json.dumps(payload))
")

RESPONSE=$(curl -s -X POST "$API_URL" \
  -H "Authorization: Bearer ${ID_TOKEN}" \
  -H "Content-Type: application/json" \
  -d "$PAYLOAD")

echo "Response: $RESPONSE"

DOC_ID=$(echo "$RESPONSE" | python3 -c "import sys,json; print(json.load(sys.stdin).get('docId',''))" 2>/dev/null)
if [ -n "$DOC_ID" ]; then
  echo "Success! Game saved with ID: $DOC_ID"
else
  echo "Upload may have failed — check response above."
fi

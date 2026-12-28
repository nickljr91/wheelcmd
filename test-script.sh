#!/bin/bash

echo "Starting test script..."
echo "This will run for 10 seconds with periodic updates"

for i in {1..10}
do
    echo "Progress: $i/10 - Working on task $i..."
    sleep 1
done

echo "Test script completed successfully!"
exit 0

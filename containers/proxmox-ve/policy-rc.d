#!/bin/sh
# Deny all service starts during image build. Packages must be installed
# with their units present but never started/enabled by postinst scripts.
exit 101

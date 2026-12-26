# Detailed Review

## 1. Power Settings Array

```
$settings = @(
    @('monitor-timeout-ac', 120),
    @('standby-timeout-ac', 240),
    @('monitor-timeout-dc', 45),
    @('standby-timeout-dc', 60)
)
```
Creates a collection of four power settings and their timeout values. 

Keeping the settings in a collection in an array allows the script to apply them using one loop instead of four separate commands. 

### Potential Issues
- The script assumes the endpoint supports these power settings
-     In that case, should something be added that detects what the endpoint supports?
- Some Windows devices, particularly those using Modern Standby, may not behave exactly as expected.
-     Modern Standby? And should something be added for this in particular?


## 2. Line 11, The Power Setting Command

The line that makes the Windows setting changes in the script. 

